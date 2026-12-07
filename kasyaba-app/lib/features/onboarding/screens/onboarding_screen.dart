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
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/safe_to_spend_card.dart';
import '../../transactions/widgets/wallet_picker_sheet.dart';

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

/// What the "Other" choice in a list is stored as, until a name is typed.
const String _other = '__other__';

/// One bank or e-wallet on the balance step.
class _WalletRow {
  /// A listed name, [_other], or null before anything is chosen.
  String? choice;
  final TextEditingController custom = TextEditingController();
  final TextEditingController amount = TextEditingController();

  String get name => switch (choice) {
    null => '',
    _other => custom.text.trim(),
    final listed => listed,
  };

  double get value =>
      double.tryParse(amount.text.replaceAll(',', '').trim()) ?? 0;

  void dispose() {
    custom.dispose();
    amount.dispose();
  }
}

/// One bill on the bills step: its name, amount and the day it is due.
class _BillRow {
  String? choice;
  final TextEditingController custom = TextEditingController();
  final TextEditingController amount = TextEditingController();
  int? dueDay;

  String get name => switch (choice) {
    null => '',
    _other => custom.text.trim(),
    final listed => listed,
  };

  double get value =>
      double.tryParse(amount.text.replaceAll(',', '').trim()) ?? 0;

  bool get isComplete => name.isNotEmpty && value > 0 && dueDay != null;

  /// Anything typed or chosen, so a half-filled row is not ignored.
  bool get isStarted =>
      choice != null || amount.text.trim().isNotEmpty || dueDay != null;

  void dispose() {
    custom.dispose();
    amount.dispose();
  }
}

/// The setup questions shown after creating an account, then a summary.
/// Nothing is saved until the user opens the dashboard from the summary.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _billStepIndex = 3;
  static const int _summaryStep = 4;

  int _step = 0;
  IncomeType? _incomeType;

  /// "I am not working or studying": shows the page that says the app is not
  /// for them yet.
  bool _notForYou = false;

  /// "How do you usually get paid?". Null until the user picks one.
  PaySchedule? _schedule;

  int _firstDay = 15;
  int _secondDay = 30;

  /// Daily and weekly pay: the payout weekday (Monday is 1).
  int? _payoutWeekday;

  /// Every 2 weeks: the last payday.
  DateTime? _lastPayday;
  final _amount = TextEditingController();
  final _dailyRate = TextEditingController();
  final _cash = TextEditingController();
  // One empty bank row to start with, and no e-wallet until one is added.
  final List<_WalletRow> _banks = [_WalletRow()];
  final List<_WalletRow> _ewallets = [];
  final List<_BillRow> _billRows = [_BillRow()];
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
    ]) {
      controller.dispose();
    }
    for (final row in [..._banks, ..._ewallets]) {
      row.dispose();
    }
    for (final row in _billRows) {
      row.dispose();
    }
    super.dispose();
  }

  bool get _isAllowance => _incomeType == IncomeType.allowance;

  /// Someone who chose "Prefer not to say" gets neutral words.
  bool get _isOther => _incomeType == IncomeType.other;

  static double _parse(TextEditingController controller) =>
      double.tryParse(controller.text.replaceAll(',', '').trim()) ?? 0;

  double get _total =>
      _parse(_cash) +
      [..._banks, ..._ewallets].fold(0.0, (sum, row) => sum + row.value);

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// What is stored: the frequency the server uses.
  PayFrequency? get _frequency => switch (_schedule) {
    PaySchedule.daily => PayFrequency.daily,
    PaySchedule.weekly => PayFrequency.weekly,
    PaySchedule.twiceAMonth => PayFrequency.twiceAMonth,
    PaySchedule.monthly => PayFrequency.monthly,
    null => null,
  };

  /// Pay per payout, exactly as entered. Daily pay is rate × workdays.
  double get _payPerPayout => _schedule == PaySchedule.daily
      ? dailyPayPerPayout(_parse(_dailyRate), kDailyWorkdays)
      : _parse(_amount);

  /// The date a dated schedule counts from: the next payout for daily and
  /// weekly pay, the last payday for every 2 weeks.
  DateTime? get _scheduleDate => switch (_frequency) {
    PayFrequency.daily => nextWeekday(_today, kDailyPayoutWeekday),
    PayFrequency.weekly =>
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
      PayFrequency.daily => true,
      PayFrequency.weekly => _payoutWeekday != null,
      PayFrequency.every2Weeks => _lastPayday != null,
      PayFrequency.twiceAMonth => _firstDay != _secondDay,
      PayFrequency.monthly => true,
    };
  }

  /// Bills with a name, an amount and a due day.
  List<_BillRow> get _completeBills => [
    for (final row in _billRows)
      if (row.isComplete) row,
  ];

  double get _billsTotal =>
      _billRows.fold(0.0, (sum, row) => sum + row.value);

  bool get _canContinue => switch (_step) {
    0 => _incomeType != null,
    1 => _payAnswered,
    // A half-filled row blocks Continue; a row left empty is ignored.
    _billStepIndex =>
      _completeBills.isNotEmpty && _billRows.every((r) => !r.isStarted || r.isComplete),
    _ => true,
  };

  void _next() {
    FocusScope.of(context).unfocus();
    setState(() => _step += 1);
  }

  void _back() => setState(() => _step -= 1);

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

  /// Leaves setup from any page. Whatever is already answered is kept; the
  /// rest can be added later in Profile and Plan.
  Future<void> _skipSetup() async {
    FocusScope.of(context).unfocus();
    final skip = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.kColors;
        return AlertDialog(
          key: const ValueKey('skip-setup-dialog'),
          backgroundColor: colors.card,
          title: Text(
            'Skip the setup?',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          content: Text(
            'You can add your pay, balance and bills later in Profile and '
            'Plan. Your daily budget shows once your pay is added.',
            style: GoogleFonts.dmSans(
              fontSize: 15,
              height: 1.45,
              color: colors.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep going'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Skip setup'),
            ),
          ],
        );
      },
    );
    if (skip == true && mounted) await _finish();
  }

  /// Moves past this page without answering it.
  void _skipStep() {
    FocusScope.of(context).unfocus();
    setState(() {
      // Skipping the bills page also forgets any half-filled bill.
      if (_step == _billStepIndex) _resetBills();
      _step += 1;
    });
  }

  /// The "not for you yet" page is only a message; going back signs out, so
  /// the account is not left half set up.
  Future<void> _leaveToLogin() async {
    setState(() => _isSaving = true);
    await ref.read(authProvider.notifier).logout();
    if (mounted) setState(() => _isSaving = false);
  }

  void _resetBills() {
    for (final row in _billRows) {
      row.dispose();
    }
    _billRows
      ..clear()
      ..add(_BillRow());
  }

  Future<void> _finish() async {
    setState(() => _isSaving = true);
    try {
      final mutator = ref.read(transactionMutatorProvider);
      // Skipped pages are left out: a pay that was never completed is not
      // saved.
      final hasPay = _payAnswered;
      final isDaily = hasPay && _frequency == PayFrequency.daily;
      if (_incomeType != null || hasPay) {
        // Pay is saved per payout, exactly as entered.
        await mutator.updateProfile(
          incomeType: _incomeType?.name,
          salaryAmount: hasPay ? (_payPerPayout * 100).round() / 100 : null,
          paydayFrequency: hasPay ? _frequency!.value : null,
          paydaySchedule: hasPay ? _savedSchedule : null,
          dailyRate: isDaily ? _parse(_dailyRate) : null,
          workdaysPerWeek: isDaily ? kDailyWorkdays : null,
          clearDailyPay: hasPay && !isDaily,
        );
      }

      // Skip wallets that already exist, so retrying never duplicates one.
      final response = await ref.read(dioProvider).get('/accounts');
      final existing = {
        for (final raw in (response.data['data'] as List<dynamic>? ?? const []))
          (raw as Map<String, dynamic>)['name']?.toString().toLowerCase(),
      };
      // Cash always exists. Each bank and e-wallet is made as the user added
      // it, one wallet per name, so a name used twice adds up.
      final wallets = <String, (String, String, double)>{
        'cash on hand': ('Cash on hand', 'cash', _parse(_cash)),
      };
      void collect(List<_WalletRow> rows, String type, String fallback) {
        for (final row in rows) {
          final name = row.name.isNotEmpty
              ? row.name
              : (row.value > 0 ? fallback : '');
          if (name.isEmpty) continue;
          final key = name.toLowerCase();
          final before = wallets[key]?.$3 ?? 0;
          wallets[key] = (name, type, before + row.value);
        }
      }

      collect(_banks, 'bank', 'Bank');
      collect(_ewallets, 'ewallet', 'E-wallet');
      for (final (name, type, balance) in wallets.values) {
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
      for (final bill in _completeBills) {
        await mutator.addBill(
          name: bill.name,
          amount: (bill.value * 100).round() / 100,
          startsOn: _nextDueDate(bill.dueDay!),
        );
      }

      final userId = ref.read(authProvider).userId;
      final onboarding = ref.read(onboardingProvider.notifier);
      if (userId != null) {
        await onboarding.saveAnswers(
          userId: userId,
          incomeType: _incomeType?.name,
          bills: [for (final bill in _completeBills) bill.name],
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

    if (_notForYou) return _notForYouPage();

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
                    TextButton(
                      key: const ValueKey('onboarding-skip-step'),
                      onPressed: _isSaving ? null : _skipStep,
                      child: Text(
                        _step == _billStepIndex
                            ? 'I am not currently paying bills'
                            : 'Skip this step',
                        style: _strong(14),
                      ),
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

  /// "Sorry, this app is not for you yet", for someone who is neither working
  /// nor studying.
  Widget _notForYouPage() {
    final colors = context.kColors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _notForYou = false);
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
                  SizedBox(
                    height: 48,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton.outlined(
                        tooltip: 'Back',
                        onPressed: _isSaving
                            ? null
                            : () => setState(() => _notForYou = false),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        const SizedBox(height: 36),
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.warning.withValues(alpha: 0.15),
                              border: Border.all(
                                color: colors.warning.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Icon(
                              Icons.info_outline_rounded,
                              size: 30,
                              color: colors.warning,
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          'Sorry, this app is not for you yet',
                          key: const ValueKey('not-for-you-title'),
                          textAlign: TextAlign.center,
                          style: _display(28),
                        ),
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            style: _muted(15),
                            children: [
                              const TextSpan(text: 'KasyaBa? is made for '),
                              TextSpan(
                                text: 'employees',
                                style: _strong(15),
                              ),
                              const TextSpan(text: ' and '),
                              TextSpan(text: 'students', style: _strong(15)),
                              const TextSpan(text: '.'),
                            ],
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        _panel([
                          Text('Why?', style: _strong(16)),
                          const SizedBox(height: 8),
                          Text(
                            'The app plans your spending around your next '
                            'salary or allowance. Without a regular salary or '
                            'allowance, the numbers would not be right for '
                            'you.',
                            style: _muted(15),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: colors.cardBorder),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                color: colors.success,
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'If you start working or studying, come '
                                  'back and choose Employee or Student.',
                                  style: _muted(14),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PillButton(
                    key: const ValueKey('not-for-you-go-back'),
                    label: 'Go back',
                    isLoading: _isSaving,
                    onPressed: _isSaving ? null : _leaveToLogin,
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
    final progress = _step >= _summaryStep ? 3 : _step;
    return Column(
      children: [
        // Kept at one height so the progress bar does not move between steps.
        SizedBox(
          height: 48,
          child: Row(
            children: [
              if (_step != 0)
                IconButton.outlined(
                  tooltip: 'Back',
                  onPressed: _isSaving ? null : _back,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: colors.textPrimary,
                  ),
                ),
              const Spacer(),
              if (_step != _summaryStep)
                TextButton(
                  key: const ValueKey('onboarding-skip-setup'),
                  onPressed: _isSaving ? null : _skipSetup,
                  child: Text('Skip setup', style: _strong(14)),
                ),
            ],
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
      'Are you working or studying?',
      'Pick the one that fits you.',
    ),
    _incomeOption(
      IncomeType.salary,
      Icons.work_outline_rounded,
      'Employee',
      'I have a job and get a salary',
    ),
    _incomeOption(
      IncomeType.allowance,
      Icons.school_outlined,
      'Student',
      'I get an allowance',
    ),
    _incomeOption(
      IncomeType.other,
      Icons.person_outline_rounded,
      'Prefer not to say',
      'I get money on a regular schedule',
    ),
    const SizedBox(height: 6),
    Center(
      child: TextButton(
        key: const ValueKey('onboarding-not-working-or-studying'),
        onPressed: () => setState(() => _notForYou = true),
        child: Text('I am not working or studying', style: _strong(15)),
      ),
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
              _payoutWeekday = null;
              _lastPayday = null;
              _resetBills();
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
    final word = _isAllowance
        ? 'Allowance'
        : _isOther
        ? 'Money received'
        : 'Take-home pay';
    return [
      ..._title(
        'QUESTION 2 OF 4',
        _isAllowance
            ? 'How do you usually get your allowance?'
            : _isOther
            ? 'How do you usually get your money?'
            : 'How do you usually get paid?',
        _isAllowance
            ? 'From family, a scholarship, or a part-time job. Use the usual amount.'
            : _isOther
            ? 'Use the usual amount that lands in your account or hand.'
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
                () => setState(() => _schedule = schedule),
              ),
          ],
        ),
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
            'Choose how you get paid.',
            style: _muted(13),
          ),
        ];
      case PayFrequency.daily:
        return [
          _moneyField(
            'onboarding-daily-rate',
            _isAllowance
                ? 'Daily allowance'
                : _isOther
                ? 'Daily amount'
                : 'Daily rate',
            _dailyRate,
          ),
          const SizedBox(height: 10),
          Text(
            'Counted as $kDailyWorkdays days a week, paid every Saturday, so '
            'your bills still get set aside.',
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
        // Twice a month is two fixed dates now; nothing picks this any more.
        return const [];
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
      'Where is your money?',
      'Type how much is in each. Leave it blank if you have none.',
    ),
    _panel([
      Row(
        children: [
          _walletHeader('cash', 'Cash', 'In your wallet'),
          SizedBox(
            width: 140,
            child: _moneyField('onboarding-cash', 'Amount', _cash),
          ),
        ],
      ),
    ]),
    const SizedBox(height: 12),
    _walletGroup(
      kind: 'bank',
      type: 'bank',
      title: 'Bank',
      subtitle: 'Your bank accounts',
      rows: _banks,
      listed: kBankChoices,
      otherLabel: 'Other bank',
      nameLabel: 'Name of the bank',
      addLabel: 'Add a bank',
      emptyText: 'None added.',
    ),
    const SizedBox(height: 12),
    _walletGroup(
      kind: 'ewallet',
      type: 'ewallet',
      title: 'E-wallet',
      subtitle: 'Like GCash or Maya',
      rows: _ewallets,
      listed: kEwalletChoices,
      otherLabel: 'Other e-wallet',
      nameLabel: 'Name of the e-wallet',
      addLabel: 'Add an e-wallet',
      emptyText: 'None added.',
    ),
    const SizedBox(height: 12),
    _panel([_line('Total', CurrencyFormatter.format(_total))]),
  ];

  Widget _walletHeader(String type, String title, String subtitle) {
    return Expanded(
      child: Row(
        children: [
          Icon(walletIcon(type), color: context.kColors.textPrimary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _strong(16)),
                Text(subtitle, style: _muted(13)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The banks or e-wallets the user has: a pick from the list (or their own
  /// name) with the amount in it, and a button for another one.
  Widget _walletGroup({
    required String kind,
    required String type,
    required String title,
    required String subtitle,
    required List<_WalletRow> rows,
    required List<String> listed,
    required String otherLabel,
    required String nameLabel,
    required String addLabel,
    required String emptyText,
  }) {
    return _panel([
      Row(children: [_walletHeader(type, title, subtitle)]),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        Text(emptyText, key: ValueKey('$kind-none'), style: _muted(14)),
      for (var i = 0; i < rows.length; i++)
        Padding(
          key: ObjectKey(rows[i]),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _choiceDropdown(
                      key: '$kind-choice-$i',
                      value: rows[i].choice,
                      listed: listed,
                      otherLabel: otherLabel,
                      hint: 'Choose',
                      onChanged: (choice) =>
                          setState(() => rows[i].choice = choice),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: TextField(
                      key: ValueKey('$kind-amount-$i'),
                      controller: rows[i].amount,
                      inputFormatters: [currencyAmountInputFormatter],
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      style: _strong(16),
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        prefixText: '₱ ',
                        prefixStyle: _strong(16),
                        hintText: '0',
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey('$kind-remove-$i'),
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      rows.removeAt(i).dispose();
                    }),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: context.kColors.textSecondary,
                    ),
                  ),
                ],
              ),
              if (rows[i].choice == _other) ...[
                const SizedBox(height: 8),
                TextField(
                  key: ValueKey('$kind-name-$i'),
                  controller: rows[i].custom,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  style: _strong(16),
                  decoration: InputDecoration(
                    labelText: nameLabel,
                    counterText: '',
                  ),
                ),
              ],
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('add-$kind'),
          onPressed: () => setState(() => rows.add(_WalletRow())),
          icon: const Icon(Icons.add_rounded, size: 20),
          label: Text(addLabel, style: _strong(14)),
        ),
      ),
    ]);
  }

  /// A list to pick from, ending with "Other" for a name that is not listed.
  Widget _choiceDropdown({
    required String key,
    required String? value,
    required List<String> listed,
    required String otherLabel,
    required String hint,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      key: ValueKey(key),
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 320,
      dropdownColor: context.kColors.card,
      style: _strong(15),
      // Closer to the edges, so a long name still fits on a small phone.
      decoration: const InputDecoration(
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      ),
      hint: Text(hint, style: _muted(15), overflow: TextOverflow.ellipsis),
      items: [
        for (final name in listed)
          DropdownMenuItem(
            value: name,
            child: Text(name, overflow: TextOverflow.ellipsis),
          ),
        DropdownMenuItem(
          value: _other,
          child: Text(otherLabel, overflow: TextOverflow.ellipsis),
        ),
      ],
      onChanged: onChanged,
    );
  }

  // ── Question 4 ─────────────────────────────────────────────────────

  List<Widget> _billStep() {
    final options = _isAllowance ? _studentBills : _salaryBills;
    return [
      ..._title(
        'QUESTION 4 OF 4',
        'Set a bill',
        'Add the bills you pay every month, how much, and when they are due.',
      ),
      for (var i = 0; i < _billRows.length; i++) ...[
        KeyedSubtree(
          key: ObjectKey(_billRows[i]),
          child: _panel([
            Row(
              children: [
                Expanded(
                  child: _choiceDropdown(
                    key: 'bill-choice-$i',
                    value: _billRows[i].choice,
                    listed: options,
                    otherLabel: 'Other bill',
                    hint: 'Choose a bill',
                    onChanged: (choice) =>
                        setState(() => _billRows[i].choice = choice),
                  ),
                ),
                IconButton(
                  key: ValueKey('bill-remove-$i'),
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    if (_billRows.length == 1) {
                      _resetBills();
                    } else {
                      _billRows.removeAt(i).dispose();
                    }
                  }),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: context.kColors.textSecondary,
                  ),
                ),
              ],
            ),
            if (_billRows[i].choice == _other) ...[
              const SizedBox(height: 10),
              TextField(
                key: ValueKey('bill-name-$i'),
                controller: _billRows[i].custom,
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
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: _moneyField(
                    'bill-amount-$i',
                    'Amount',
                    _billRows[i].amount,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('bill-day-$i'),
                    initialValue: _billRows[i].dueDay,
                    isExpanded: true,
                    menuMaxHeight: 320,
                    dropdownColor: context.kColors.card,
                    style: _strong(15),
                    decoration: const InputDecoration(
                      labelText: 'Due day',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    items: [
                      for (var day = 1; day <= 31; day++)
                        DropdownMenuItem(
                          value: day,
                          child: Text(ordinalDay(day)),
                        ),
                    ],
                    onChanged: (day) =>
                        setState(() => _billRows[i].dueDay = day),
                  ),
                ),
              ],
            ),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('add-bill'),
          onPressed: () => setState(() => _billRows.add(_BillRow())),
          icon: const Icon(Icons.add_rounded, size: 20),
          label: Text('Add a bill', style: _strong(14)),
        ),
      ),
      const SizedBox(height: 6),
      _panel([
        _line('Total each month', CurrencyFormatter.format(_billsTotal)),
      ]),
      const SizedBox(height: 10),
      Text(
        'We will remind you 1 day before each due date. Not paying any bills '
        'right now? Use the button below.',
        style: _muted(13),
      ),
      const SizedBox(height: 8),
      Text(
        'The list follows the expense groups of the PSA Family Income and '
        'Expenditure Survey (FIES).',
        style: _muted(12),
      ),
    ];
  }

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
      for (final bill in _completeBills)
        BillItem(
          id: 'setup-${bill.name}',
          name: bill.name,
          amount: bill.value,
          dueDate: _nextDueDate(bill.dueDay!),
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
      if (_payAnswered)
        SafeToSpendCard(calc: calc)
      else
        _panel([
          Text('Your pay is not added yet', style: _strong(16)),
          const SizedBox(height: 6),
          Text(
            'Your daily budget needs your pay and payday. Add them any time '
            'in Profile.',
            key: const ValueKey('onboarding-summary-no-pay'),
            style: _muted(14),
          ),
        ]),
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
