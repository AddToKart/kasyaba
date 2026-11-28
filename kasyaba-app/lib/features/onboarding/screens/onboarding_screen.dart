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
import '../../../core/utils/calendar_day.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';

const List<String> _salaryBills = [
  'Rent',
  'Electricity',
  'Water',
  'Internet',
  'Phone plan',
  'Loan payment',
  'Subscriptions',
  'Insurance',
  'Something else',
];

const List<String> _studentBills = [
  'Tuition',
  'Dorm or boarding',
  'Fare and commute',
  'Load and data',
  'School supplies',
  'Subscriptions',
  'Org fees',
  'Something else',
];

/// The four setup questions shown after creating an account, then a summary.
/// Nothing is saved until the user opens the dashboard from the summary.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _summaryStep = 4;

  int _step = 0;
  IncomeType? _incomeType;
  PayFrequency _frequency = PayFrequency.twiceAMonth;
  int _firstDay = 15;
  int _secondDay = 30;
  DateTime? _nextDate;
  final _amount = TextEditingController();
  final _cash = TextEditingController();
  final _bank = TextEditingController();
  final _ewallet = TextEditingController();
  final Set<String> _bills = {};
  bool _isSaving = false;

  @override
  void dispose() {
    _amount.dispose();
    _cash.dispose();
    _bank.dispose();
    _ewallet.dispose();
    super.dispose();
  }

  bool get _hasIncome => _incomeType != IncomeType.other;

  bool get _isAllowance => _incomeType == IncomeType.allowance;

  static double _parse(TextEditingController controller) =>
      double.tryParse(controller.text.replaceAll(',', '').trim()) ?? 0;

  double get _total => _parse(_cash) + _parse(_bank) + _parse(_ewallet);

  int get _effectiveFirstDay =>
      _isAllowance && _frequency == PayFrequency.monthly && _nextDate != null
      ? _nextDate!.day
      : _firstDay;

  String get _savedSchedule => buildPaydaySchedule(
    frequency: _frequency,
    firstDay: _effectiveFirstDay,
    secondDay: _secondDay,
    nextDate: _nextDate ?? DateTime.now(),
  );

  bool get _needsDate =>
      _frequency.usesDate ||
      (_isAllowance && _frequency == PayFrequency.monthly);

  bool get _canContinue => switch (_step) {
    0 => _incomeType != null,
    1 =>
      _parse(_amount) > 0 &&
          (!_needsDate || _nextDate != null) &&
          (_frequency != PayFrequency.twiceAMonth || _firstDay != _secondDay),
    _ => true,
  };

  void _next() {
    FocusScope.of(context).unfocus();
    setState(() {
      // "Something else" has no regular payday to ask about.
      _step += (_step == 0 && !_hasIncome) ? 2 : 1;
    });
  }

  void _back() {
    setState(() => _step -= (_step == 2 && !_hasIncome) ? 2 : 1);
  }

  Future<void> _finish() async {
    setState(() => _isSaving = true);
    try {
      final mutator = ref.read(transactionMutatorProvider);
      final monthly = monthlyAmount(_parse(_amount), _frequency);
      await mutator.updateProfile(
        incomeType: _incomeType!.name,
        salaryAmount: _hasIncome ? (monthly * 100).round() / 100 : null,
        paydayFrequency: _hasIncome ? _frequency.value : null,
        paydaySchedule: _hasIncome ? _savedSchedule : null,
      );

      // Skip wallets that already exist, so retrying never duplicates one.
      final response = await ref.read(dioProvider).get('/accounts');
      final existing = {
        for (final raw in (response.data['data'] as List<dynamic>? ?? const []))
          (raw as Map<String, dynamic>)['name']?.toString().toLowerCase(),
      };
      final wallets = [
        ('Cash Wallet', 'cash', _parse(_cash)),
        ('Bank', 'bank', _parse(_bank)),
        ('E-wallet', 'ewallet', _parse(_ewallet)),
      ];
      for (final (name, type, balance) in wallets) {
        // Every user gets a cash wallet; others only when they hold money.
        if (type != 'cash' && balance <= 0) continue;
        if (existing.contains(name.toLowerCase())) continue;
        await mutator.createAccount(
          name: name,
          type: type,
          openingBalance: balance,
        );
      }

      final userId = ref.read(authProvider).userId;
      final onboarding = ref.read(onboardingProvider.notifier);
      if (userId != null) {
        await onboarding.saveAnswers(
          userId: userId,
          incomeType: _incomeType!.name,
          bills: _bills.where((b) => b != 'Something else').toList(),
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

  Future<void> _skip() async {
    // Read first: completing onboarding removes this screen.
    final ensureWallet = ref.read(defaultAccountProvider);
    // The setup questions can wait, but the tutorial is still shown.
    ref.read(tourStepProvider.notifier).state = 0;
    await ref.read(onboardingProvider.notifier).complete();
    // Give a skipped setup the same empty wallet other new accounts get.
    await ensureWallet();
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
                        1 => _amountStep(),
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
                  ] else
                    PillButton(
                      label: 'Continue',
                      onPressed: _canContinue ? _next : null,
                    ),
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
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: Row(
            children: [
              if (_step > 0)
                IconButton.outlined(
                  tooltip: 'Back',
                  onPressed: _isSaving ? null : _back,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: colors.textPrimary,
                  ),
                ),
              Expanded(
                child: Text(
                  'STEP 2 OF 2',
                  textAlign: TextAlign.center,
                  style: _muted(12).copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
              // Never trap a user who cannot or does not want to finish.
              TextButton(
                onPressed: _isSaving ? null : _skip,
                child: Text('Skip for now', style: _muted(13)),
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
                    color: i <= _step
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
      style: _muted(12).copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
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
      'Salary',
      'Paid on a regular schedule',
    ),
    _incomeOption(
      IncomeType.allowance,
      Icons.school_outlined,
      'Allowance',
      'From family or a scholarship',
    ),
    _incomeOption(
      IncomeType.other,
      Icons.refresh_rounded,
      'Something else',
      'Gifts, savings, other income',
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
              _frequency = type == IncomeType.allowance
                  ? PayFrequency.weekly
                  : PayFrequency.twiceAMonth;
              _nextDate = null;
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

  List<Widget> _amountStep() {
    final frequencies = _isAllowance
        ? const [
            PayFrequency.weekly,
            PayFrequency.every2Weeks,
            PayFrequency.monthly,
          ]
        : PayFrequency.values;
    // Say exactly which amount to type, since it changes the math.
    final amountLabel = _frequency.usesDate
        ? 'Amount each time'
        : 'Amount per month';

    return [
      ..._title(
        'QUESTION 2 OF 4',
        _isAllowance
            ? 'How much is your allowance?'
            : 'How much do you take home?',
        _isAllowance
            ? 'From family, a scholarship, or a part-time job. Use the usual amount.'
            : 'Use your net pay, after tax and deductions.',
      ),
      _panel([
        _label('HOW OFTEN'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final frequency in frequencies)
              _chip(
                frequency.label,
                _frequency == frequency,
                () => setState(() => _frequency = frequency),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _moneyField('onboarding-amount', amountLabel, _amount),
        const SizedBox(height: 16),
        if (_needsDate) ...[
          _label(_isAllowance ? 'NEXT ALLOWANCE' : 'NEXT PAYDAY'),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(
              _nextDate == null
                  ? 'Choose a date'
                  : DateFormat('EEE, MMM d').format(_nextDate!),
              style: _strong(15),
            ),
          ),
        ] else ...[
          _label(
            _frequency == PayFrequency.monthly ? 'PAYDAY' : 'PAYDAYS',
          ),
          Row(
            children: [
              Expanded(
                child: _dayDropdown(
                  'first-payday',
                  _firstDay,
                  (day) => setState(() => _firstDay = day),
                ),
              ),
              if (_frequency == PayFrequency.twiceAMonth) ...[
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
          if (_frequency == PayFrequency.twiceAMonth &&
              _firstDay == _secondDay)
            Text(
              'Choose two different days.',
              style: _muted(13).copyWith(color: context.kColors.danger),
            ),
        ],
      ]),
    ];
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDate ?? tomorrow,
      firstDate: tomorrow,
      lastDate: DateTime(now.year, now.month + 2, now.day),
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) setState(() => _nextDate = picked);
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
      _moneyField('onboarding-ewallet', 'E-wallet (GCash, Maya)', _ewallet),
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
        'Tap all that apply.',
      ),
      _panel([
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final bill in options)
              _chip(
                bill,
                _bills.contains(bill),
                () => setState(() {
                  if (!_bills.remove(bill)) _bills.add(bill);
                }),
              ),
          ],
        ),
      ]),
      const SizedBox(height: 12),
      Text(
        '${_bills.length} selected. You add amounts and due dates in Plan, under Bills.',
        style: _muted(13),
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
      paydayFrequency: _hasIncome ? _frequency.value : 'semi-monthly',
      paydaySchedule: _hasIncome ? _savedSchedule : '15th & 30th',
    );
    final calc = calculateDailySafeSpend(
      totalLiquidBalance: _total,
      bills: const [],
      goals: const [],
      profile: profile,
    );

    return [
      ..._title(
        'ALL DONE',
        firstName.isEmpty ? "You're all set." : "You're all set, $firstName.",
        'Here is what Kasyaba worked out for you.',
      ),
      _panel([
        _label('SAFE TO SPEND TODAY'),
        FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(
            '${CurrencyFormatter.format(calc.dailySafeSpend)} / day',
            style: _display(34),
          ),
        ),
        Text(
          _hasIncome
              ? 'For the next ${daysPhrase(calc.daysUntilPayday)}, until ${DateFormat('MMM d').format(calc.nextPayday)}'
              : 'Assumes paydays on the 15th and 30th. You can change this in Profile.',
          style: _muted(13),
        ),
        Divider(height: 28, color: context.kColors.divider),
        _line('Balance', CurrencyFormatter.format(_total)),
        if (_hasIncome)
          _line(
            _isAllowance ? 'Next allowance' : 'Next payday',
            '${DateFormat('MMM d').format(calc.nextPayday)} · '
                '${CurrencyFormatter.format(amountPerPayday(_parse(_amount), _frequency))}',
          ),
      ]),
      if (_bills.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          'Bills are not counted yet. Add their amounts and due dates in Plan, under Bills.',
          style: _muted(13),
        ),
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
      style: _muted(12).copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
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
      labelStyle: _strong(14).copyWith(
        color: selected ? colors.onPrimaryButton : colors.textPrimary,
      ),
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
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
