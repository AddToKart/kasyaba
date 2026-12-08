import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/profile_summary.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import 'edit_sheet.dart';

/// "Edit: Salary". The same questions as the quick setup, so the pay can be
/// set up again when it changes. Returns true when saved.
Future<bool> showEditPaySheet(
  BuildContext context, {
  required UserProfile profile,
  required String? incomeType,
}) async {
  final saved = await showKasyabaSheet<bool>(
    context: context,
    builder: (_) => EditPaySheet(profile: profile, incomeType: incomeType),
  );
  return saved ?? false;
}

class EditPaySheet extends ConsumerStatefulWidget {
  final UserProfile profile;
  final String? incomeType;

  const EditPaySheet({super.key, required this.profile, this.incomeType});

  @override
  ConsumerState<EditPaySheet> createState() => _EditPaySheetState();
}

class _EditPaySheetState extends ConsumerState<EditPaySheet> {
  final _amount = TextEditingController();
  final _dailyRate = TextEditingController();
  PaySchedule? _schedule;
  int _firstDay = 15;
  int _secondDay = 30;
  int? _weekday;
  bool _saving = false;
  String? _error;

  String get _noun => payNoun(widget.incomeType);
  bool get _isAllowance => widget.incomeType == 'allowance';
  bool get _isOther => widget.incomeType == 'other';

  static String _plain(double value) => value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    final salary = p.salaryAmount ?? 0;
    final freq = PayFrequency.parse(p.paydayFrequency);
    if (salary > 0 && freq != null) {
      final saved = PaySchedule.of(freq);
      // A student has no twice a month, so that answer has to be chosen again.
      _schedule = paySchedulesFor(widget.incomeType).contains(saved)
          ? saved
          : null;
      if (freq == PayFrequency.daily) {
        _dailyRate.text = _plain(p.dailyRate ?? (salary / kDailyWorkdays));
      } else {
        _amount.text = _plain(salary);
      }
      final days = scheduleDays(p.paydaySchedule);
      if (days.isNotEmpty) _firstDay = days.first;
      if (days.length >= 2) _secondDay = days[1];
      _weekday = scheduleWeekday(p.paydaySchedule);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _dailyRate.dispose();
    super.dispose();
  }

  static double _parse(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  PayFrequency? get _frequency => switch (_schedule) {
    PaySchedule.daily => PayFrequency.daily,
    PaySchedule.weekly => PayFrequency.weekly,
    PaySchedule.twiceAMonth => PayFrequency.twiceAMonth,
    PaySchedule.monthly => PayFrequency.monthly,
    null => null,
  };

  double get _payPerPayout => _schedule == PaySchedule.daily
      ? dailyPayPerPayout(_parse(_dailyRate), kDailyWorkdays)
      : _parse(_amount);

  DateTime? get _scheduleDate => switch (_frequency) {
    PayFrequency.daily => nextWeekday(_today, kDailyPayoutWeekday),
    PayFrequency.weekly =>
      _weekday == null ? null : nextWeekday(_today, _weekday!),
    _ => null,
  };

  String get _savedSchedule => buildPaydaySchedule(
    frequency: _frequency ?? PayFrequency.twiceAMonth,
    firstDay: _firstDay,
    secondDay: _secondDay,
    nextDate: _scheduleDate ?? _today,
  );

  bool get _answered {
    final frequency = _frequency;
    if (frequency == null || _payPerPayout <= 0) return false;
    return switch (frequency) {
      PayFrequency.daily => true,
      PayFrequency.weekly => _weekday != null,
      PayFrequency.every2Weeks => true,
      PayFrequency.twiceAMonth => _firstDay != _secondDay,
      PayFrequency.monthly => true,
    };
  }

  Future<void> _save() async {
    if (!_answered) return;
    final isDaily = _frequency == PayFrequency.daily;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(transactionMutatorProvider)
          .updateProfile(
            salaryAmount: (_payPerPayout * 100).round() / 100,
            paydayFrequency: _frequency!.value,
            paydaySchedule: _savedSchedule,
            dailyRate: isDaily ? _parse(_dailyRate) : null,
            workdaysPerWeek: isDaily ? kDailyWorkdays : null,
            clearDailyPay: !isDaily,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(
          error,
          fallback: 'Could not save. Check your connection.',
        );
      });
    }
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    final colors = context.kColors;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        AppHaptics.selectionClick();
        onTap();
      },
      showCheckmark: true,
      checkmarkColor: colors.onPrimaryButton,
      selectedColor: colors.primaryButton,
      backgroundColor: colors.canvas,
      side: BorderSide(color: colors.cardBorderStrong),
      shape: const StadiumBorder(),
      labelStyle: sheetStrong(context, 14).copyWith(
        color: selected ? colors.onPrimaryButton : colors.textPrimary,
      ),
    );
  }

  Widget _money(String key, String label, TextEditingController controller) {
    return TextField(
      key: ValueKey(key),
      controller: controller,
      inputFormatters: [currencyAmountInputFormatter],
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: sheetStrong(context, 18),
      decoration: InputDecoration(
        labelText: label,
        prefixText: '₱ ',
        prefixStyle: sheetStrong(context, 18),
        hintText: '0',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: sheetMuted(context, 12).copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _day(String key, int value, ValueChanged<int> onChanged) {
    return DropdownButtonFormField<int>(
      key: ValueKey(key),
      initialValue: value,
      menuMaxHeight: 320,
      isExpanded: true,
      dropdownColor: context.kColors.card,
      style: sheetStrong(context, 15),
      items: [
        for (var day = 1; day <= 31; day++)
          DropdownMenuItem(value: day, child: Text(ordinalDay(day))),
      ],
      onChanged: (day) {
        if (day != null) onChanged(day);
      },
    );
  }

  List<Widget> _fields() {
    switch (_frequency) {
      case null:
        return [Text('Choose how you get it.', style: sheetMuted(context, 13))];
      case PayFrequency.daily:
        return [
          _money(
            'pay-daily-rate',
            _isAllowance
                ? 'Daily allowance'
                : _isOther
                ? 'Daily amount'
                : 'Daily rate',
            _dailyRate,
          ),
          const SizedBox(height: 10),
          Text(
            'Counted as $kDailyWorkdays days a week, paid every Saturday.',
            style: sheetMuted(context, 13),
          ),
        ];
      case PayFrequency.weekly:
        return [
          _money('pay-amount', 'How much each time?', _amount),
          const SizedBox(height: 16),
          _heading('WHICH DAY'),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            children: [
              for (var day = 1; day <= 7; day++)
                _chip(
                  weekdayNames[day - 1].substring(0, 3),
                  _weekday == day,
                  () => setState(() => _weekday = day),
                ),
            ],
          ),
        ];
      case PayFrequency.every2Weeks:
        return const [];
      case PayFrequency.twiceAMonth:
      case PayFrequency.monthly:
        final twice = _frequency == PayFrequency.twiceAMonth;
        return [
          _money('pay-amount', 'How much each time?', _amount),
          const SizedBox(height: 16),
          _heading(twice ? 'DAYS YOU GET IT' : 'DAY YOU GET IT'),
          Row(
            children: [
              Expanded(
                child: _day(
                  'pay-first-day',
                  _firstDay,
                  (d) => setState(() => _firstDay = d),
                ),
              ),
              if (twice) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _day(
                    'pay-second-day',
                    _secondDay,
                    (d) => setState(() => _secondDay = d),
                  ),
                ),
              ],
            ],
          ),
          if (twice && _firstDay == _secondDay)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Choose two different days.',
                style: sheetMuted(context, 13).copyWith(
                  color: context.kColors.danger,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'A day past the end of a month becomes its last day.',
            style: sheetMuted(context, 13),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return EditSheetFrame(
      title: 'Edit: $_noun',
      isSaving: _saving,
      error: _error,
      onSave: _answered ? _save : null,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              _isAllowance
                  ? 'HOW DO YOU GET YOUR ALLOWANCE?'
                  : _isOther
                  ? 'HOW DO YOU GET YOUR MONEY?'
                  : 'HOW DO YOU GET PAID?',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final schedule in paySchedulesFor(widget.incomeType))
                  _chip(
                    payScheduleLabel(schedule, isStudent: _isAllowance),
                    _schedule == schedule,
                    () => setState(() => _schedule = schedule),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            ..._fields(),
            if (_answered) ...[
              const SizedBox(height: 12),
              Text(
                '${describePay(_payPerPayout, _frequency!.value, _savedSchedule)} · '
                'next on ${DateFormat('MMM d').format(computeNextPayday(_today, frequency: _frequency!.value, schedule: _savedSchedule))}',
                key: const ValueKey('pay-summary'),
                style: sheetStrong(context, 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
