import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../tour/tour.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/safe_to_spend_card.dart';

/// The bill chips follow the expense groups of the PSA Family Income and
/// Expenditure Survey (FIES): housing, water and electricity; information and
/// communication; insurance and financial services.
const List<String> _salaryBills = [
  'Rent',
  'Electricity',
  'Water',
  'Internet',
  'Phone plan',
  'Loan payment',
  'Subscriptions',
  'Insurance',
];

const List<String> _studentBills = [
  'Tuition',
  'Dorm or boarding',
  'Fare and commute',
  'Load and data',
  'School supplies',
  'Subscriptions',
  'Org fees',
];

/// Opens a text field for a bill name not in the list.
const String _others = 'Others';

/// Answers question 4 for people without bills. Selecting it clears the rest.
const String _none = 'None';

/// One ticked bill on the amounts step.
class _BillAnswer {
  final TextEditingController amount = TextEditingController();
  int? dueDay;

  double get value =>
      double.tryParse(amount.text.replaceAll(',', '').trim()) ?? 0;

  bool get isComplete => value > 0 && dueDay != null;
}

/// The setup questions shown after creating an account, then a summary.
/// Nothing is saved until the user opens the dashboard from the summary.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _billAmountsStep = 4;
  static const int _summaryStep = 5;

  int _step = 0;
  IncomeType? _incomeType;

  /// "How do you usually get paid?". Null until the user picks one.
  PaySchedule? _schedule;

  /// Under "Twice a month": fixed dates or every 2 weeks. Null until picked.
  PayFrequency? _twiceAMonthKind;
  int _firstDay = 15;
  int _secondDay = 30;

  /// Daily and weekly pay: the payout weekday (Monday is 1).
  int? _payoutWeekday;
  int _workdays = 6;

  /// Every 2 weeks: the last payday.
  DateTime? _lastPayday;
  final _amount = TextEditingController();
  final _dailyRate = TextEditingController();
  final _cash = TextEditingController();
  final _bank = TextEditingController();
  final _ewallet = TextEditingController();
  final _otherBill = TextEditingController();
  final Set<String> _bills = {};
  final Map<String, _BillAnswer> _billAnswers = {};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // Asked once, after sign-up and before question 1.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _askIsItForYou();
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _amount,
      _dailyRate,
      _cash,
      _bank,
      _ewallet,
      _otherBill,
    ]) {
      controller.dispose();
    }
    for (final answer in _billAnswers.values) {
      answer.amount.dispose();
    }
    super.dispose();
  }

  bool get _isAllowance => _incomeType == IncomeType.allowance;

  static double _parse(TextEditingController controller) =>
      double.tryParse(controller.text.replaceAll(',', '').trim()) ?? 0;

  double get _total => _parse(_cash) + _parse(_bank) + _parse(_ewallet);

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// What is stored: the frequency the server uses.
  PayFrequency? get _frequency => switch (_schedule) {
    PaySchedule.daily => PayFrequency.daily,
    PaySchedule.weekly => PayFrequency.weekly,
    PaySchedule.twiceAMonth => _twiceAMonthKind,
    PaySchedule.monthly => PayFrequency.monthly,
    null => null,
  };

  /// Pay per payout, exactly as entered. Daily pay is rate × workdays.
  double get _payPerPayout => _schedule == PaySchedule.daily
      ? dailyPayPerPayout(_parse(_dailyRate), _workdays)
      : _parse(_amount);

  /// The date a dated schedule counts from: the next payout for daily and
  /// weekly pay, the last payday for every 2 weeks.
  DateTime? get _scheduleDate => switch (_frequency) {
    PayFrequency.daily || PayFrequency.weekly =>
      _payoutWeekday == null ? null : nextWeekday(_today, _payoutWeekday!),
    PayFrequency.every2Weeks => _lastPayday,
    _ => null,
  };

  String get _savedSchedule => buildPaydaySchedule(
    frequency: _frequency ?? PayFrequency.twiceAMonth,
    firstDay: _firstDay,
    secondDay: _secondDay,
    nextDate: _scheduleDate ?? _today,
  );

  bool get _payAnswered {
    final frequency = _frequency;
    if (frequency == null || _payPerPayout <= 0) return false;
    return switch (frequency) {
      PayFrequency.daily || PayFrequency.weekly => _payoutWeekday != null,
      PayFrequency.every2Weeks => _lastPayday != null,
      PayFrequency.twiceAMonth => _firstDay != _secondDay,
      PayFrequency.monthly => true,
    };
  }

  /// Ticked bills that name a bill, with the "Others" name in place.
  List<String> get _namedBills => [
    for (final bill in _bills)
      if (bill != _none && bill != _others) bill,
    if (_bills.contains(_others) && _otherBill.text.trim().isNotEmpty)
      _otherBill.text.trim(),
  ];

  bool get _canContinue => switch (_step) {
    0 => _incomeType != null,
    1 => _payAnswered,
    3 =>
      _bills.isNotEmpty &&
          (!_bills.contains(_others) || _otherBill.text.trim().isNotEmpty),
    _billAmountsStep => _namedBills.every(
      (bill) => _answerFor(bill).isComplete,
    ),
    _ => true,
  };

  _BillAnswer _answerFor(String bill) =>
      _billAnswers.putIfAbsent(bill, _BillAnswer.new);

  /// Bills ticked without a full amount and due day.
  List<String> get _missingBills => [
    for (final bill in _namedBills)
      if (!_answerFor(bill).isComplete) bill,
  ];

  void _toggleBill(String bill) {
    setState(() {
      if (_bills.remove(bill)) return;
      if (bill == _none) {
        _bills.clear();
      } else {
        _bills.remove(_none);
      }
      _bills.add(bill);
    });
  }

  void _next() {
    FocusScope.of(context).unfocus();
    setState(() {
      // Without named bills there are no amounts to ask for.
      _step = _step == 3 && _namedBills.isEmpty ? _summaryStep : _step + 1;
    });
  }

  void _back() => setState(() {
    _step = _step == _summaryStep && _namedBills.isEmpty ? 3 : _step - 1;
  });

  Future<void> _askIsItForYou() async {
    final showTour = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final colors = dialogContext.kColors;
        return AlertDialog(
          backgroundColor: colors.card,
          title: Text(
            'Is KasyaBa for you?',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          content: Text(
            'KasyaBa is for employees and students who get pay or allowance on '
            'a set schedule and want to know how much they can safely spend '
            'before the next one. It is not for business bookkeeping or '
            'tracking investments.',
            style: GoogleFonts.dmSans(
              fontSize: 15,
              height: 1.45,
              color: colors.textSecondary,
            ),
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actionsOverflowButtonSpacing: 8,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Not sure, show me how it works'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Yes, this is for me'),
            ),
          ],
        );
      },
    );
    if (showTour == true && mounted) await _showTour();
  }

  /// The one-minute tour's cards, then back to question 1.
  Future<void> _showTour() async {
    var index = 0;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final colors = dialogContext.kColors;
          final step = kTourSteps[index];
          final isLast = index == kTourSteps.length - 1;
          return AlertDialog(
            backgroundColor: colors.card,
            title: Text(
              step.title,
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.body,
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    height: 1.45,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${index + 1} of ${kTourSteps.length}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Skip'),
              ),
              FilledButton(
                onPressed: isLast
                    ? () => Navigator.of(dialogContext).pop()
                    : () => setDialogState(() => index += 1),
                child: Text(isLast ? 'Start setup' : 'Next'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _finish() async {
    setState(() => _isSaving = true);
    try {
      final mutator = ref.read(transactionMutatorProvider);
      final isDaily = _frequency == PayFrequency.daily;
      // Pay is saved per payout, exactly as entered.
      await mutator.updateProfile(
        incomeType: _incomeType!.name,
        salaryAmount: (_payPerPayout * 100).round() / 100,
        paydayFrequency: _frequency!.value,
        paydaySchedule: _savedSchedule,
        dailyRate: isDaily ? _parse(_dailyRate) : null,
        workdaysPerWeek: isDaily ? _workdays : null,
        clearDailyPay: !isDaily,
      );

      // Skip wallets that already exist, so retrying never duplicates one.
      final response = await ref.read(dioProvider).get('/accounts');
      final existing = {
        for (final raw in (response.data['data'] as List<dynamic>? ?? const []))
          (raw as Map<String, dynamic>)['name']?.toString().toLowerCase(),
      };
      final wallets = [
        ('Cash on hand', 'cash', _parse(_cash)),
        ('Bank', 'bank', _parse(_bank)),
        ('E-wallet', 'ewallet', _parse(_ewallet)),
      ];
      // All three are created, even at zero, so each can always be picked
      // when adding activity.
      for (final (name, type, balance) in wallets) {
        if (existing.contains(name.toLowerCase()) ||
            (type == 'cash' && existing.contains('cash wallet'))) {
          continue;
        }
        await mutator.createAccount(
          name: name,
          type: type,
          openingBalance: balance,
        );
      }

      // Bills with an amount and due day repeat monthly from their next date.
      for (final bill in _namedBills) {
        final answer = _answerFor(bill);
        if (!answer.isComplete) continue;
        await mutator.addBill(
          name: bill,
          amount: (answer.value * 100).round() / 100,
          startsOn: _nextDueDate(answer.dueDay!),
        );
      }

      final userId = ref.read(authProvider).userId;
      final onboarding = ref.read(onboardingProvider.notifier);
      if (userId != null) {
        // Bills without an amount stay listed until they are added in Plan.
        await onboarding.saveAnswers(
          userId: userId,
          incomeType: _incomeType!.name,
          bills: _namedBills,
        );
      }
      ref.invalidate(onboardingBillsProvider);
      ref.invalidate(incomeTypeProvider);
      ref.invalidate(userProfileProvider);
      // The tour ends with the "You are all set" message.
      ref.read(tourStepProvider.notifier).state = 0;
      await onboarding.complete();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not save your setup. Check your connection.',
        ),
      );
    }
  }

  /// The next [day] of the month from today, moved to the last day of a
  /// shorter month.
  DateTime _nextDueDate(int day) {
    final today = _today;
    for (var offset = 0; offset <= 1; offset++) {
      final last = DateTime(today.year, today.month + offset + 1, 0).day;
      final date = DateTime(
        today.year,
        today.month + offset,
        day > last ? last : day,
      );
      if (!date.isBefore(today)) return date;
    }
    return DateTime(today.year, today.month + 1, day);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: KasyabaBackground(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  const SizedBox(height: 18),
                  Expanded(
                    child: ListView(
                      key: ValueKey(_step),
                      children: switch (_step) {
                        0 => _incomeStep(),
                        1 => _payStep(),
                        2 => _balanceStep(),
                        3 => _billStep(),
                        _billAmountsStep => _billAmountsStepWidgets(),
                        _ => _summary(),
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_step == _summaryStep) ...[
                    PillButton(
                      label: 'Open my dashboard',
                      isLoading: _isSaving,
                      onPressed: _isSaving ? null : _finish,
                    ),
                    TextButton(
                      onPressed: _isSaving
                          ? null
                          : () => setState(() => _step = 0),
                      child: Text('Edit my answers', style: _strong(14)),
                    ),
                  ] else ...[
                    PillButton(
                      label: 'Continue',
                      onPressed: _canContinue ? _next : null,
                    ),
                    if (_step == _billAmountsStep)
                      TextButton(
                        onPressed: () => setState(() => _step = _summaryStep),
                        child: Text('Skip for now', style: _strong(14)),
                      ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Safe-to-spend is calculated on your device.',
                    textAlign: TextAlign.center,
                    style: _muted(12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final colors = context.kColors;
    // The bill amounts belong to question 4.
    final progress = _step >= _billAmountsStep ? 3 : _step;
    return Column(
      children: [
        // Kept at one height so the progress bar does not move between steps.
        SizedBox(
          height: 48,
          child: Align(
            alignment: Alignment.centerLeft,
            child: _step == 0
                ? null
                : IconButton.outlined(
                    tooltip: 'Back',
                    onPressed: _isSaving ? null : _back,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= progress
                        ? colors.textPrimary
                        : colors.textSecondary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _title(String eyebrow, String title, String subtitle) => [
    Text(
      eyebrow,
      style: _muted(12).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
    ),
    const SizedBox(height: 8),
    Text(title, style: _display(30)),
    const SizedBox(height: 8),
    Text(subtitle, style: _muted(15)),
    const SizedBox(height: 22),
  ];

  // ── Question 1 ─────────────────────────────────────────────────────

  List<Widget> _incomeStep() => [
    ..._title(
      'QUESTION 1 OF 4',
      'How does your money come in?',
      'Pick what fits. You can change your pay details later in Profile.',
    ),
    _incomeOption(
      IncomeType.salary,
      Icons.account_balance_wallet_outlined,
      'Employee',
      'Paid on a regular schedule',
    ),
    _incomeOption(
      IncomeType.allowance,
      Icons.school_outlined,
      'Student',
      'From family or a scholarship',
    ),
  ];

  Widget _incomeOption(
    IncomeType type,
    IconData icon,
    String title,
    String subtitle,
  ) {
    final colors = context.kColors;
    final selected = _incomeType == type;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            AppHaptics.selectionClick();
            setState(() {
              if (_incomeType == type) return;
              _incomeType = type;
              _schedule = null;
              _twiceAMonthKind = null;
              _payoutWeekday = null;
              _lastPayday = null;
              _bills.clear();
            });
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: selected ? colors.textPrimary : colors.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: colors.textPrimary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: _strong(16)),
                      Text(subtitle, style: _muted(13)),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? colors.textPrimary : colors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Question 2 ─────────────────────────────────────────────────────

  List<Widget> _payStep() {
    final word = _isAllowance ? 'Allowance' : 'Take-home pay';
    return [
      ..._title(
        'QUESTION 2 OF 4',
        _isAllowance
            ? 'How do you usually get your allowance?'
            : 'How do you usually get paid?',
        _isAllowance
            ? 'From family, a scholarship, or a part-time job. Use the usual amount.'
            : 'Use your take-home pay, after tax and deductions.',
      ),
      _panel([
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final schedule in PaySchedule.values)
              _chip(
                schedule.label,
                _schedule == schedule,
                () => setState(() {
                  _schedule = schedule;
                  // Daily (arawan) pay is usually paid on Saturday.
                  if (schedule == PaySchedule.daily) {
                    _payoutWeekday ??= DateTime.saturday;
                  }
                }),
              ),
          ],
        ),
        if (_schedule == PaySchedule.twiceAMonth) ...[
          const SizedBox(height: 16),
          _label('WHEN DOES IT COME?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in const [
                PayFrequency.twiceAMonth,
                PayFrequency.every2Weeks,
              ])
                _chip(
                  kind.label,
                  _twiceAMonthKind == kind,
                  () => setState(() => _twiceAMonthKind = kind),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        ..._payFields(word),
      ]),
      if (_payAnswered) ...[
        const SizedBox(height: 12),
        Text(
          '${describePay(_payPerPayout, _frequency!.value, _savedSchedule)} · '
          'next on ${DateFormat('MMM d').format(computeNextPayday(_today, frequency: _frequency!.value, schedule: _savedSchedule))}',
          key: const ValueKey('onboarding-pay-summary'),
          style: _strong(14),
        ),
      ],
    ];
  }

  List<Widget> _payFields(String word) {
    switch (_frequency) {
      case null:
        return [
          Text(
            _schedule == PaySchedule.twiceAMonth
                ? 'Choose fixed dates or every 2 weeks.'
                : 'Choose how you get paid.',
            style: _muted(13),
          ),
        ];
      case PayFrequency.daily:
        return [
          _moneyField(
            'onboarding-daily-rate',
            _isAllowance ? 'Daily allowance' : 'Daily rate',
            _dailyRate,
          ),
          const SizedBox(height: 16),
          _label(_isAllowance ? 'SCHOOL DAYS PER WEEK' : 'WORKDAYS PER WEEK'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var days = 1; days <= 7; days++)
                _chip(
                  '$days',
                  _workdays == days,
                  () => setState(() => _workdays = days),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _label('PAID EVERY'),
          _weekdayPicker(),
          const SizedBox(height: 10),
          Text(
            'Daily pay is counted once a week, so your bills still get set aside.',
            style: _muted(13),
          ),
        ];
      case PayFrequency.weekly:
        return [
          _moneyField('onboarding-amount', '$word per payout', _amount),
          const SizedBox(height: 16),
          _label('PAID EVERY'),
          _weekdayPicker(),
        ];
      case PayFrequency.every2Weeks:
        return [
          _moneyField('onboarding-amount', '$word per payout', _amount),
          const SizedBox(height: 16),
          _label('LAST PAYDAY'),
          OutlinedButton.icon(
            onPressed: _pickLastPayday,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(
              _lastPayday == null
                  ? 'Choose a date'
                  : DateFormat('EEE, MMM d').format(_lastPayday!),
              style: _strong(15),
            ),
          ),
        ];
      case PayFrequency.twiceAMonth:
      case PayFrequency.monthly:
        final twice = _frequency == PayFrequency.twiceAMonth;
        return [
          _moneyField('onboarding-amount', '$word per payout', _amount),
          const SizedBox(height: 16),
          _label(twice ? 'PAYDAYS' : 'PAYDAY'),
          Row(
            children: [
              Expanded(
                child: _dayDropdown(
                  'first-payday',
                  _firstDay,
                  (day) => setState(() => _firstDay = day),
                ),
              ),
              if (twice) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _dayDropdown(
                    'second-payday',
                    _secondDay,
                    (day) => setState(() => _secondDay = day),
                  ),
                ),
              ],
            ],
          ),
          if (twice && _firstDay == _secondDay)
            Text(
              'Choose two different days.',
              style: _muted(13).copyWith(color: context.kColors.danger),
            ),
          const SizedBox(height: 8),
          Text(
            'A day past the end of a month becomes its last day.',
            style: _muted(13),
          ),
        ];
    }
  }

  Widget _weekdayPicker() {
    return Wrap(
      spacing: 6,
      runSpacing: 8,
      children: [
        for (var day = 1; day <= 7; day++)
          _chip(
            weekdayNames[day - 1].substring(0, 3),
            _payoutWeekday == day,
            () => setState(() => _payoutWeekday = day),
          ),
      ],
    );
  }

  Future<void> _pickLastPayday() async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      helpText: 'Last payday',
      initialDate: _lastPayday ?? today,
      firstDate: today.subtract(const Duration(days: 60)),
      lastDate: today,
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) setState(() => _lastPayday = picked);
  }

  Widget _dayDropdown(String key, int value, ValueChanged<int> onChanged) {
    return DropdownButtonFormField<int>(
      key: ValueKey(key),
      initialValue: value,
      menuMaxHeight: 320,
      dropdownColor: context.kColors.card,
      style: _strong(15),
      items: [
        for (var day = 1; day <= 31; day++)
          DropdownMenuItem(value: day, child: Text(ordinalDay(day))),
      ],
      onChanged: (day) {
        if (day != null) onChanged(day);
      },
    );
  }

  // ── Question 3 ─────────────────────────────────────────────────────

  List<Widget> _balanceStep() => [
    ..._title(
      'QUESTION 3 OF 4',
      'What do you have right now?',
      "Your starting balance, so day one isn't ₱0.",
    ),
    _panel([
      _moneyField('onboarding-cash', 'Cash on hand', _cash),
      const SizedBox(height: 14),
      _moneyField('onboarding-bank', 'Bank account', _bank),
      const SizedBox(height: 14),
      _moneyField('onboarding-ewallet', 'E-wallet', _ewallet),
      const SizedBox(height: 8),
      Text('e.g. GCash, Maya, BDO, BPI, etc.', style: _muted(13)),
      Divider(height: 28, color: context.kColors.divider),
      _line('Total balance', CurrencyFormatter.format(_total)),
    ]),
  ];

  // ── Question 4 ─────────────────────────────────────────────────────

  List<Widget> _billStep() {
    final options = _isAllowance ? _studentBills : _salaryBills;
    return [
      ..._title(
        'QUESTION 4 OF 4',
        'Which bills do you pay regularly?',
        'Tap all that apply. Next, you add their amounts.',
      ),
      _panel([
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final bill in [...options, _others, _none])
              _chip(bill, _bills.contains(bill), () => _toggleBill(bill)),
          ],
        ),
        if (_bills.contains(_others)) ...[
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('onboarding-other-bill'),
            controller: _otherBill,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: _strong(16),
            decoration: const InputDecoration(
              labelText: 'Name of the bill',
              hintText: 'e.g. Gym, Cable TV, etc.',
              counterText: '',
            ),
          ),
        ],
      ]),
      const SizedBox(height: 12),
      Text(switch (_bills) {
        _ when _bills.isEmpty => 'Choose at least one to continue.',
        _ when _bills.contains(_none) =>
          'No problem. You can add a bill any time in Plan, under Bills.',
        _ => '${_bills.length} selected.',
      }, style: _muted(13)),
      const SizedBox(height: 8),
      Text(
        'The list follows the expense groups of the PSA Family Income and '
        'Expenditure Survey (FIES).',
        style: _muted(12),
      ),
    ];
  }

  List<Widget> _billAmountsStepWidgets() => [
    ..._title(
      'QUESTION 4 OF 4',
      'How much are your bills?',
      'Add each amount and the day it is due every month.',
    ),
    for (final bill in _namedBills) ...[
      _panel([
        Text(bill, style: _strong(16)),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: _moneyField(
                'bill-amount-$bill',
                'Amount',
                _answerFor(bill).amount,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<int>(
                key: ValueKey('bill-day-$bill'),
                initialValue: _answerFor(bill).dueDay,
                menuMaxHeight: 320,
                dropdownColor: context.kColors.card,
                style: _strong(15),
                decoration: const InputDecoration(
                  labelText: 'Due day',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
                items: [
                  for (var day = 1; day <= 31; day++)
                    DropdownMenuItem(value: day, child: Text(ordinalDay(day))),
                ],
                onChanged: (day) =>
                    setState(() => _answerFor(bill).dueDay = day),
              ),
            ),
          ],
        ),
      ]),
      const SizedBox(height: 10),
    ],
    Text(
      'You can skip this, but your safe-to-spend waits until every bill has an amount.',
      style: _muted(13),
    ),
  ];

  // ── Summary ────────────────────────────────────────────────────────

  List<Widget> _summary() {
    final displayName = ref.watch(authProvider).displayName ?? '';
    final firstName = displayName.trim().split(' ').first;
    final profile = UserProfile(
      id: '',
      email: '',
      salaryAmount: _payPerPayout,
      paydayFrequency: _frequency?.value,
      paydaySchedule: _savedSchedule,
    );
    final bills = [
      for (final bill in _namedBills)
        if (_answerFor(bill).isComplete)
          BillItem(
            id: 'setup-$bill',
            name: bill,
            amount: _answerFor(bill).value,
            dueDate: _nextDueDate(_answerFor(bill).dueDay!),
          ),
    ];
    final calc = calculateSafeToSpend(
      cash: _total,
      bills: bills,
      goals: const [],
      profile: profile,
    );

    return [
      ..._title(
        'ALL DONE',
        firstName.isEmpty ? "You're all set." : "You're all set, $firstName.",
        'Here is what KasyaBa? worked out for you.',
      ),
      SafeToSpendCard(
        calc: calc,
        payPerPayout: _payPerPayout,
        missingBillAmounts: _missingBills.length,
      ),
      if (_missingBills.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('After setup, add them in Plan, under Bills.', style: _muted(13)),
      ],
    ];
  }

  // ── Shared pieces ──────────────────────────────────────────────────

  TextStyle _display(double size) => GoogleFonts.bricolageGrotesque(
    fontSize: size,
    height: 1.15,
    fontWeight: FontWeight.w700,
    color: context.kColors.textPrimary,
  );

  TextStyle _strong(double size) => GoogleFonts.dmSans(
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: context.kColors.textPrimary,
  );

  TextStyle _muted(double size) => GoogleFonts.dmSans(
    fontSize: size,
    height: 1.4,
    color: context.kColors.textSecondary,
  );

  Widget _panel(List<Widget> children) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: _muted(12).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
    ),
  );

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(label, style: _muted(14)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(value, textAlign: TextAlign.right, style: _strong(15)),
        ),
      ],
    ),
  );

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
      labelStyle: _strong(
        14,
      ).copyWith(color: selected ? colors.onPrimaryButton : colors.textPrimary),
    );
  }

  Widget _moneyField(
    String key,
    String label,
    TextEditingController controller,
  ) {
    return TextField(
      key: ValueKey(key),
      controller: controller,
      inputFormatters: [currencyAmountInputFormatter],
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: _strong(18),
      decoration: InputDecoration(
        labelText: label,
        prefixText: '₱ ',
        prefixStyle: _strong(18),
        hintText: '0',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
    );
  }
}
