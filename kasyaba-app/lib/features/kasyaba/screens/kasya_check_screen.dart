import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/kasya_history_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/bill_schedule.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/kasya_verdict.dart';
import '../../../core/utils/next_payday_estimate.dart';
import '../../../shared/widgets/account_picker_sheet.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../savings/screens/create_goal_screen.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import '../widgets/kasya_calculation_dialog.dart';
import '../data/purchase_presets.dart';
import '../widgets/quick_picks.dart';
import 'kasya_history_screen.dart';

const String kasyaCheckRoute = '/planning/check';

/// Opens the KasyaBa? purchase check.
void openKasyaCheck(BuildContext context) => context.push(kasyaCheckRoute);

const List<int> _tenureOptions = [3, 6, 12, 24];

enum _Stage { input, checking, result }

/// KasyaBa?: type a price, then see whether it fits in safe to spend.
/// Percent used = price (or the monthly installment) ÷ safe to spend × 100.
/// Everything is calculated on the device from the same inputs as safe to
/// spend; an installment also gets a monthly check.
class KasyaCheckScreen extends ConsumerStatefulWidget {
  const KasyaCheckScreen({super.key});

  @override
  ConsumerState<KasyaCheckScreen> createState() => _KasyaCheckScreenState();
}

class _KasyaCheckScreenState extends ConsumerState<KasyaCheckScreen>
    with SingleTickerProviderStateMixin {
  final _amountController = TextEditingController();
  final _itemController = TextEditingController();
  final _interestController = TextEditingController();
  late final AnimationController _checking;

  _Stage _stage = _Stage.input;
  bool _installment = false;
  int _tenureMonths = 3;
  String? _accountId;
  bool _isSavingPlanned = false;
  bool _plannedSaved = false;

  /// The current result is already in History.
  bool _recorded = false;

  /// The figures shown when the planned expense was saved. Saving it reserves
  /// that money, which must not count the same purchase twice on this result.
  SafeToSpendCalculation? _heldCalc;
  NextPaydayEstimate? _heldEstimate;

  /// The two date questions, answered before checking so the forecast and what
  /// gets saved use the same dates. A single purchase is today until another
  /// day is chosen. A payment plan has no date until the user picks one.
  DateTime? _buyDate;
  DateTime? _firstDueDate;

  @override
  void initState() {
    super.initState();
    _checking = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _stage = _Stage.result);
      }
    });
  }

  @override
  void dispose() {
    _checking.dispose();
    _amountController.dispose();
    _itemController.dispose();
    _interestController.dispose();
    super.dispose();
  }

  void _usePreset(PurchasePreset preset) {
    _itemController.text = preset.name;
    _amountController.text = '${preset.price}';
  }

  double get _price => double.tryParse(_amountController.text) ?? 0;

  static DateTime _dayOf(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime get _today => _dayOf(DateTime.now());

  /// Bills are only listed about two months ahead, so a payment plan has to
  /// start by then to show in Plan. A single purchase can be anywhere in the
  /// 12 months that are forecast.
  DateTime _lastDate({required bool isPlan}) =>
      addMonthsClamped(_today, isPlan ? 2 : 12);

  /// True until a payment plan has been given its first due date.
  bool get _needsDate => _installment && _firstDueDate == null;

  /// The date being checked, kept from slipping into the past.
  DateTime get _purchaseDate {
    final chosen = _installment ? _firstDueDate : _buyDate;
    if (chosen == null || !chosen.isAfter(_today)) return _today;
    return chosen;
  }

  bool get _isToday => _purchaseDate == _today;

  /// "today", or "on Dec 15".
  String get _onDate =>
      _isToday ? 'today' : 'on ${DateFormat('MMM d').format(_purchaseDate)}';

  /// The next paycheck's estimate when it is what pays for this, or null when
  /// today's money does. This follows safe-to-spend: a bill due on payday is
  /// still held back from today's money, but a planned purchase that day comes
  /// out of the new pay. Without pay set up, it is always today's money.
  NextPaydayEstimate? _paycheckFor(
    SafeToSpendCalculation calc,
    NextPaydayEstimate? estimate,
  ) {
    if (_isToday) return null;
    final payday = _dayOf(calc.nextPayday);
    final fromPaycheck = _installment
        ? _purchaseDate.isAfter(payday)
        : !_purchaseDate.isBefore(payday);
    return fromPaycheck ? estimate : null;
  }

  /// Opens the calendar on [initial]. Null if it was cancelled.
  Future<DateTime?> _askDate({
    required bool isPlan,
    required DateTime initial,
  }) async {
    AppHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    final picked = await showDatePicker(
      context: context,
      // Short, so the calendar's heading fits a small phone. The full question
      // is above the field.
      helpText: isPlan ? 'First installment due' : 'Purchase date',
      initialDate: initial,
      firstDate: _today,
      lastDate: _lastDate(isPlan: isPlan),
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    return picked == null || !mounted ? null : _dayOf(picked);
  }

  Future<void> _pickDate() async {
    final isPlan = _installment;
    final picked = await _askDate(isPlan: isPlan, initial: _purchaseDate);
    if (picked == null) return;
    setState(() {
      if (isPlan) {
        _firstDueDate = picked;
      } else {
        _buyDate = picked;
      }
      _plannedSaved = false;
    });
  }

  /// The tip's payment plan. It needs its own first due date before it can be
  /// checked, so that is asked first if it has not been.
  Future<void> _tryPlan(int months) async {
    var due = _firstDueDate;
    if (due == null) {
      due = await _askDate(isPlan: true, initial: _purchaseDate);
      if (due == null) return;
    }
    setState(() {
      _installment = true;
      _tenureMonths = months;
      _firstDueDate = due;
      _plannedSaved = false;
    });
  }

  double get _interestRate =>
      double.tryParse(_interestController.text.trim()) ?? 0;

  String get _itemName {
    final text = _itemController.text.trim();
    return text.isEmpty ? 'This purchase' : text;
  }

  InstallmentComparison _installmentFor(int months) =>
      calculateInstallmentComparison(
        purchaseAmount: _price,
        tenureMonths: months,
        monthlyInterestRatePercent: _interestRate,
      );

  /// [amount] against today's money, or against [paycheck] when it is paid
  /// from that one.
  KasyaCheck _checkOn(
    double amount,
    SafeToSpendCalculation calc,
    NextPaydayEstimate? paycheck, {
    bool withoutGoals = false,
  }) {
    final goals = withoutGoals
        ? (paycheck?.goalSavings ?? calc.savings)
        : 0.0;
    return KasyaCheck(
      costToday: amount,
      safeCash: (paycheck?.safeCash ?? calc.total) + goals,
    );
  }

  /// The monthly check for an installment: free money each month. It needs
  /// the pay per payout, so without pay set up there is none.
  MonthlyRoom? _roomFor(
    SafeToSpendCalculation calc,
    UserProfile? profile,
    List<BillItem> bills, {
    bool withoutGoals = false,
  }) {
    if ((profile?.salaryAmount ?? 0) <= 0) return null;
    return MonthlyRoom(
      payPerPayout: profile?.salaryAmount ?? 0,
      lowestPaydays: lowestPaydaysInMonth(calc.paydayFrequency),
      monthlyBills: monthlyBillsIn(bills, _today),
      goalSavingsPerPayday: withoutGoals
          ? 0
          : calc.goalReserves.fold(0.0, (sum, g) => sum + g.savePerPayday),
    );
  }

  void _startCheck() {
    AppHaptics.mediumImpact();
    FocusScope.of(context).unfocus();
    _plannedSaved = false;
    _recorded = false;
    _heldCalc = null;
    _heldEstimate = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _stage = _Stage.result);
      return;
    }
    setState(() => _stage = _Stage.checking);
    _checking.forward(from: 0);
  }

  void _backToInput() {
    _heldCalc = null;
    _recorded = false;
    _checking.stop();
    setState(() => _stage = _Stage.input);
  }

  /// Opened from the Forecast tab, not pushed from another page.
  bool get _isTabRoot =>
      GoRouter.maybeOf(context)?.routeInformationProvider.value.uri.path ==
      '/planning';

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/dashboard');
    }
  }

  /// Puts the result in History, once, as soon as there is a verdict.
  void _record(KasyaVerdict verdict) {
    if (_recorded) return;
    _recorded = true;
    final entry = KasyaHistoryEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      item: _itemName,
      amount: _price,
      verdict: verdict,
      date: _purchaseDate,
      checkedAt: DateTime.now(),
      isInstallment: _installment,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(kasyaHistoryProvider.notifier).add(entry));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final dashboardAsync = ref.watch(dashboardProvider);
    final balancesAsync = ref.watch(accountBalancesProvider);
    final billsAsync = ref.watch(billsProvider);
    final goalsAsync = ref.watch(goalsProvider);
    final profileAsync = ref.watch(userProfileProvider);
    final plannedAsync = ref.watch(plannedTransactionsProvider);
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const [];
    final excluded = ref.watch(excludedAccountsProvider);

    final inputs = <AsyncValue<Object?>>[
      dashboardAsync,
      balancesAsync,
      billsAsync,
      goalsAsync,
      profileAsync,
      plannedAsync,
    ];
    // A verdict built on missing data would treat it as ₱0, so every input
    // must be present before a check can run.
    final hasError = inputs.any((v) => v.hasError && !v.hasValue);
    final isReady = !hasError && inputs.every((v) => v.hasValue);

    SafeToSpendCalculation? calc;
    if (isReady) {
      calc = calculateSafeToSpend(
        cash: adjustedLiquidBalance(
          dashboardTotalBalance: dashboardAsync.requireValue.totalBalance,
          accountBalances: balancesAsync.requireValue,
          excludedAccountIds: excluded,
        ),
        bills: billsAsync.requireValue,
        goals: goalsAsync.requireValue,
        profile: profileAsync.requireValue,
        planned: plannedAsync.requireValue,
        excludedAccountIds: excluded,
      );
    }
    final estimate = calc == null
        ? null
        : estimateNextPayday(
            current: calc,
            goals: goalsAsync.requireValue,
            profile: profileAsync.requireValue,
            bills: billsAsync.requireValue,
            planned: plannedAsync.requireValue,
            excludedAccountIds: excluded,
          );
    final account = accounts.isEmpty
        ? null
        : accounts.firstWhere(
            (a) => a.id == _accountId,
            orElse: () => accounts.first,
          );

    // A bill without an amount would count as ₱0, so no check is given.
    final missingBills = ref.watch(missingBillAmountsProvider);

    final Widget body;
    if (_stage == _Stage.checking) {
      body = _buildChecking(calc);
    } else if (_stage == _Stage.result && (_heldCalc ?? calc) != null) {
      body = _buildResult(
        (_heldCalc ?? calc)!,
        _heldCalc == null ? estimate : _heldEstimate,
        account,
        profileAsync.valueOrNull,
        billsAsync.valueOrNull ?? const [],
      );
    } else {
      body = _buildInput(
        calc,
        estimate,
        account,
        accounts,
        hasError,
        missingBills.length,
      );
    }

    return PopScope(
      canPop: _stage == _Stage.input,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToInput();
      },
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: KasyabaBackground(
          child: SafeArea(bottom: false, child: body),
        ),
      ),
    );
  }

  // ── Input ──────────────────────────────────────────────────────────

  Widget _buildInput(
    SafeToSpendCalculation? calc,
    NextPaydayEstimate? estimate,
    Account? account,
    List<Account> accounts,
    bool hasError,
    int missingBills,
  ) {
    final colors = context.kColors;
    final price = _price;

    final dateQuestion = _installment
        ? 'When should your first installment be due?'
        : 'When will you buy it?';

    return ListView(
      // Scrolling to the rest of the form puts the keyboard away.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        20,
        16,
        20,
        DashboardTokens.dockClearance,
      ),
      children: [
        Row(
          children: [
            // This is the Forecast tab itself, so there is nowhere to go back.
            if (!_isTabRoot) ...[
              _CircleButton(
                icon: Icons.arrow_back_rounded,
                label: 'Back',
                onTap: _leave,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('KasyaBa?', style: _display(24)),
                  Text('Check a purchase before you spend.', style: _muted(13)),
                ],
              ),
            ),
            _CircleButton(
              icon: Icons.info_outline_rounded,
              label: 'How we calculate',
              onTap: calc == null
                  ? null
                  : () => showKasyaCalculationDialog(context, calc: calc),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'How much is it?',
          textAlign: TextAlign.center,
          style: _muted(13),
        ),
        _buildAmountField(),
        // No verdict while typing: it is given only by "Check it".
        const SizedBox(height: 14),
        if (hasError) ...[
          const SizedBox(height: 8),
          Text(
            'Live account data is unavailable. Reconnect and try again.',
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.danger),
          ),
        ],
        if (missingBills > 0) ...[
          const SizedBox(height: 8),
          Text(
            'Add the amounts of your $missingBills ${missingBills == 1 ? 'bill' : 'bills'} first, so the check counts them.',
            key: const ValueKey('kasya-missing-bills'),
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.warning),
          ),
          TextButton(
            onPressed: () => context.go('/bills'),
            child: Text('Add bill amounts', style: _strong(14)),
          ),
        ],
        const SizedBox(height: 10),
        // One tap fills in a common purchase; typing your own stays below.
        QuickPicks(onPick: (preset) => setState(() => _usePreset(preset))),
        const SizedBox(height: 10),
        _fieldShell(
          label: 'Item',
          child: TextField(
            key: const ValueKey('kasya-item'),
            controller: _itemController,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            maxLength: 60,
            style: _strong(15),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              counterText: '',
              hintText: 'e.g. New phone',
              hintStyle: _muted(15),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          trailing: Icon(
            Icons.edit_outlined,
            size: 18,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        _fieldShell(
          label: 'From',
          onTap: accounts.isEmpty
              ? null
              : () async {
                  final picked = await showKasyabaAccountPicker(
                    context: context,
                    accounts: accounts,
                    selectedId: account?.id,
                    balances: ref.read(accountBalancesProvider).valueOrNull,
                  );
                  if (picked != null && mounted) {
                    setState(() => _accountId = picked.id);
                  }
                },
          child: Text(account?.name ?? 'No wallet yet', style: _strong(15)),
          trailing: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        _Segments(
          labels: const ['Pay in full', 'Installment'],
          selected: _installment ? 1 : 0,
          onSelected: (i) => setState(() => _installment = i == 1),
        ),
        if (_installment) ...[
          const SizedBox(height: 10),
          // The chosen number of months is filled in, like other choices.
          Row(
            children: [
              for (final months in _tenureOptions) ...[
                if (months != _tenureOptions.first) const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: _tenureMonths == months,
                    child: CategoryChoicePill(
                      label: '${months}m',
                      isSelected: _tenureMonths == months,
                      onTap: () => setState(() => _tenureMonths = months),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          // On its own line, so it stays readable on narrow phones.
          TextField(
            key: const ValueKey('kasya-interest'),
            controller: _interestController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: _strong(14),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Interest % per month (optional)',
              hintText: '0',
              labelStyle: _muted(12),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(dateQuestion, style: _strong(14)),
        ),
        _fieldShell(
          label: 'Date',
          onTap: _pickDate,
          trailing: Icon(
            Icons.calendar_today_outlined,
            size: 18,
            color: colors.textSecondary,
          ),
          child: Text(
            _needsDate
                ? 'Choose a date'
                : _isToday
                ? 'Today, ${DateFormat('MMM d').format(_purchaseDate)}'
                : DateFormat('EEE, MMM d, yyyy').format(_purchaseDate),
            key: const ValueKey('kasya-date'),
            style: _needsDate ? _muted(15) : _strong(15),
          ),
        ),
        const SizedBox(height: 16),
        PillButton(
          label: 'Check it',
          onPressed:
              calc != null && price > 0 && !_needsDate && missingBills == 0
              ? _startCheck
              : null,
          height: 54,
        ),
        const SizedBox(height: 16),
        _HistoryLink(
          entries: ref.watch(kasyaHistoryProvider),
          onTap: () => context.push(kasyaHistoryRoute),
        ),
      ],
    );
  }

  /// Typed with the phone's own number keyboard.
  Widget _buildAmountField() {
    final colors = context.kColors;
    final style = _display(46);
    final isEmpty = _amountController.text.isEmpty;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '₱',
          style: style.copyWith(
            color: isEmpty ? colors.textSecondary : null,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: IntrinsicWidth(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 96),
              child: TextField(
                key: const ValueKey('kasya-amount'),
                controller: _amountController,
                inputFormatters: [currencyAmountInputFormatter],
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                style: style,
                cursorColor: colors.textPrimary,
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  hintText: '0',
                  hintStyle: style.copyWith(color: colors.textSecondary),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Checking ───────────────────────────────────────────────────────

  Widget _buildChecking(SafeToSpendCalculation? calc) {
    final colors = context.kColors;
    final payday = calc == null
        ? 'your next pay'
        : DateFormat('MMM d').format(calc.nextPayday);
    final steps = [
      'Your cash in every wallet',
      'Bills due before $payday',
      'Savings for this pay',
      'Planned expenses',
      'Comparing ways to pay',
    ];

    // Shorter phones get smaller circles and tighter spacing, so the note at
    // the bottom is not left under the bottom bar.
    final isShort = MediaQuery.sizeOf(context).height < 820;
    final ring = isShort ? 176.0 : 240.0;
    // The progress circle fits closely around the logo, which keeps its shape.
    final progressSize = isShort ? 116.0 : 144.0;
    final logoWidth = progressSize * 0.66;

    return AnimatedBuilder(
      animation: _checking,
      builder: (context, _) {
        final done = (_checking.value * steps.length).floor();
        return ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            isShort ? 4 : 24,
            20,
            DashboardTokens.dockClearance,
          ),
          children: [
            Center(
              child: SizedBox(
                width: ring,
                height: ring,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final (size, strength) in [
                      (ring, 0.35),
                      ((ring + progressSize) / 2, 0.65),
                    ])
                      Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.cardBorder.withValues(
                              alpha: colors.cardBorder.a * strength,
                            ),
                          ),
                        ),
                      ),
                    SizedBox(
                      width: progressSize,
                      height: progressSize,
                      child: CircularProgressIndicator(
                        value: _checking.value,
                        strokeWidth: 3,
                        color: colors.primaryButton,
                        backgroundColor: colors.cardBorder,
                      ),
                    ),
                    Image.asset(
                      'assets/images/brand/splash_logo.png',
                      key: const ValueKey('kasya-checking-logo'),
                      width: logoWidth,
                      height: logoWidth * 528 / 512,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: isShort ? 10 : 28),
            Text(
              'Checking ${CurrencyFormatter.format(_price)}',
              textAlign: TextAlign.center,
              style: _display(26),
            ),
            Text(
              '$_itemName · $_onDate',
              textAlign: TextAlign.center,
              style: _muted(14),
            ),
            SizedBox(height: isShort ? 12 : 20),
            _Panel(
              child: Column(
                children: [
                  for (var i = 0; i < steps.length; i++)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: isShort ? 5 : 9),
                      child: Row(
                        children: [
                          Icon(
                            i < done
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 24,
                            color: i <= done
                                ? colors.textPrimary
                                : colors.textMuted,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              steps[i],
                              style: i <= done ? _strong(14) : _muted(14),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: isShort ? 12 : 18),
            Text(
              'Checked on your device, from the same numbers as your safe to spend.',
              textAlign: TextAlign.center,
              style: _muted(12),
            ),
          ],
        );
      },
    );
  }

  // ── Result ─────────────────────────────────────────────────────────

  Widget _buildResult(
    SafeToSpendCalculation calc,
    NextPaydayEstimate? estimate,
    Account? account,
    UserProfile? profile,
    List<BillItem> bills,
  ) {
    final colors = context.kColors;
    final price = _price;
    final plan = _installment ? _installmentFor(_tenureMonths) : null;
    final cost = plan?.monthlyInstallment ?? price;
    // The chosen date decides which safe money the price is compared with.
    final later = _paycheckFor(calc, estimate);
    KasyaCheck checkOn(double amount, {bool withoutGoals = false}) => _checkOn(
      amount,
      calc,
      later,
      withoutGoals: withoutGoals,
    );
    final check = checkOn(cost);
    final payday = DateFormat('MMM d').format(calc.nextPayday);

    // Installments also get the monthly check, so later months are covered
    // too. It is worked out on the device from pay, bills and goal savings.
    final room = plan == null ? null : _roomFor(calc, profile, bills);
    final hasPay = (profile?.salaryAmount ?? 0) > 0;
    final roomUnknown = plan != null && room == null;

    KasyaVerdict finalFor(double amount, {bool withoutGoals = false}) {
      final first = checkOn(amount, withoutGoals: withoutGoals).verdict;
      final monthlyRoom = plan == null
          ? null
          : _roomFor(calc, profile, bills, withoutGoals: withoutGoals);
      return monthlyRoom == null
          ? first
          : lowerVerdict(first, roomVerdict(amount, monthlyRoom.room));
    }

    final isOnline = ref.watch(isOnlineProvider);
    final KasyaVerdict verdict = finalFor(cost);
    _record(verdict);

    // The shortest installment plan that would turn a stretch into "Kasya".
    int? tipMonths;
    double? tipMonthly;
    // Offered only while the date is one a payment plan can start on.
    if (plan == null &&
        check.verdict != KasyaVerdict.kasya &&
        !_purchaseDate.isAfter(_lastDate(isPlan: true))) {
      // A plan is only offered when its monthly payment fits the month too.
      final tipRoom = _roomFor(calc, profile, bills);
      for (final months in _tenureOptions) {
        final monthly = _installmentFor(months).monthlyInstallment;
        final fitsRoom =
            tipRoom == null || roomVerdict(monthly, tipRoom.room) == KasyaVerdict.kasya;
        if (checkOn(monthly).verdict == KasyaVerdict.kasya && fitsRoom) {
          tipMonths = months;
          tipMonthly = monthly;
          break;
        }
      }
    }

    // An Active goal makes the difference between verdicts: pausing it would
    // give more room.
    final hasGoalSavings = (later?.goalSavings ?? calc.savings) > 0;
    final goalMakesDifference =
        hasGoalSavings &&
        finalFor(cost, withoutGoals: true).index < verdict.index;

    final verdictColor = _verdictColor(verdict);
    final String message;
    if (verdict != check.verdict && room != null) {
      message =
          'The first payment fits your safe to spend, but ${CurrencyFormatter.format(cost)} a month is too much of your free ${CurrencyFormatter.format(room.room)} each month, so the months after may not fit.';
    } else {
      message = _verdictMessage(check, plan, later);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        20,
        16,
        20,
        DashboardTokens.dockClearance,
      ),
      children: [
        Row(
          children: [
            _CircleButton(
              icon: Icons.arrow_back_rounded,
              label: 'Back',
              onTap: _backToInput,
            ),
            Expanded(
              child: Text(
                'Result',
                textAlign: TextAlign.center,
                style: _strong(17),
              ),
            ),
            const SizedBox(width: 48),
          ],
        ),
        const SizedBox(height: 14),
        _Panel(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_itemName, style: _strong(16)),
                    if (account != null)
                      Text('From ${account.name}', style: _muted(13)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(CurrencyFormatter.format(price), style: _strong(16)),
                  _buildDateTag(),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Panel(
          borderColor: verdictColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _verdictTitle(verdict),
                      style: _display(28).copyWith(color: verdictColor),
                    ),
                  ),
                  Formulas.kasyaVerdict,
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: verdictColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(_verdictBadge(verdict), style: _strong(12)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(message, style: _muted(14)),
              if (roomUnknown) ...[
                const SizedBox(height: 10),
                Text(
                  hasPay
                      ? 'This answer only covers your safe to spend.'
                      : 'Add your salary in Profile to check that later payments fit too. This answer only covers your safe to spend.',
                  key: const ValueKey('kasya-room-unknown'),
                  style: _muted(12.5),
                ),
              ],
              if (goalMakesDifference) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('kasya-pause-goal'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => context.go('/goals'),
                    child: Text(
                      'Pause a goal to free up more money.',
                      style: _strong(13.5),
                    ),
                  ),
                ),
              ],
              Divider(height: 24, color: colors.divider),
              _line(
                later == null
                    ? 'Safe to spend until $payday'
                    : 'Estimated safe to spend from $payday',
                check.safeCash > 0 ? check.safeCash : 0,
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (check.shareUsed ?? 1).clamp(0.0, 1.0),
                  minHeight: 12,
                  color: verdictColor,
                  backgroundColor: colors.textSecondary.withValues(alpha: 0.25),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    check.percentUsed == null
                        ? 'This costs ${CurrencyFormatter.format(check.costToday)}'
                        : 'This costs ${CurrencyFormatter.format(check.costToday)} · ${check.percentUsed}% used',
                    key: const ValueKey('kasya-percent-used'),
                    style: _muted(12.5),
                  ),
                  Text(
                    check.verdict == KasyaVerdict.hindiKasya
                        ? 'Short by ${CurrencyFormatter.format(check.shortBy)}'
                        : 'You keep ${CurrencyFormatter.format(check.safeCashLeft)}',
                    style: _muted(12.5),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (later != null) ...[
          const SizedBox(height: 10),
          _buildEstimatePanel(later),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: Text('Payment details', style: _strong(17))),
            if (later == null)
              _CircleButton(
              icon: Icons.info_outline_rounded,
              label: 'How we calculate',
              onTap: () => showKasyaCalculationDialog(
                context,
                calc: calc,
                check: check,
                room: room,
                purchaseLabel: plan == null
                    ? '$_itemName · pay in full'
                    : '$_itemName · 1st of $_tenureMonths',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Panel(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  plan == null
                      ? 'PAY IN FULL'
                      : 'PAY IN INSTALLMENT ($_tenureMonths MONTHS)',
                  style: _muted(12).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              _line(
                plan == null
                    ? 'Paid $_onDate'
                    : 'Due $_onDate (1st of $_tenureMonths)',
                -check.costToday,
              ),
              if (plan != null) ...[
                _textLine(
                  'Then each month',
                  '${CurrencyFormatter.format(plan.monthlyInstallment)} × ${_tenureMonths - 1}',
                ),
                if (plan.totalInterest > 0)
                  _line('Total interest', plan.totalInterest),
                if (room != null)
                  _line('Free money each month', room.room),
              ],
              _line('Safe to spend left', check.safeCashLeft),
            ],
          ),
        ),
        if (tipMonths != null) ...[
          const SizedBox(height: 10),
          _Panel(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tip: pay in $tipMonths months (${CurrencyFormatter.format(tipMonthly!)} a month) and a first payment $_onDate would be Kasya.',
                    style: _muted(13),
                  ),
                ),
                TextButton(
                  onPressed: () => _tryPlan(tipMonths!),
                  child: Text('Try', style: _strong(14)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        // A payment plan is saved as a bill, which cannot wait offline.
        if (plan != null && !isOnline && !_plannedSaved) ...[
          Text(
            'Adding a payment plan needs a connection.',
            textAlign: TextAlign.center,
            style: _muted(12.5),
          ),
          const SizedBox(height: 8),
        ],
        PillButton(
          label: switch ((plan != null, _plannedSaved)) {
            (false, false) => 'Add as planned expense',
            (false, true) => 'Added as planned expense',
            (true, false) => 'Add all $_tenureMonths payments to my plan',
            (true, true) => 'Added to your plan',
          },
          height: 54,
          // Not offered until the answer is in.
          onPressed:
              account == null ||
                  _isSavingPlanned ||
                  _plannedSaved ||
                  (plan != null && !isOnline)
              ? null
              : () => _addPlannedExpense(
                  calc,
                  estimate,
                  account,
                  check.costToday,
                ),
        ),
        const SizedBox(height: 10),
        PillButton(
          label: 'Save for it as a goal',
          variant: PillButtonVariant.secondary,
          height: 48,
          onPressed: () => context.push(
            '/goals/new',
            extra: GoalDraft(name: _itemController.text.trim(), amount: price),
          ),
        ),
        const SizedBox(height: 10),
        PillButton(
          label: 'Remind me on $payday',
          variant: PillButtonVariant.secondary,
          height: 48,
          onPressed: () => _remindOnPayday(calc),
        ),
      ],
    );
  }

  static double _centavos(double amount) => (amount * 100).round() / 100;

  /// Saves every payment as one monthly bill, from the first due date to the
  /// last. These are the dates the forecast showed.
  Future<void> _addPaymentPlan(DateTime first, double amount) async {
    final amortization = await findAmortizationCategory(ref);
    await ref
        .read(transactionMutatorProvider)
        .addBill(
          name: '$_itemName installment',
          amount: _centavos(amount),
          startsOn: first,
          endsOn: addMonthsClamped(first, _tenureMonths - 1),
          categoryId: amortization?.id,
        );
  }

  /// Saves the purchase on the date chosen before checking. Nothing leaves the
  /// balance now: a single purchase stays planned until it is confirmed, and a
  /// payment plan becomes bills to pay.
  Future<void> _addPlannedExpense(
    SafeToSpendCalculation calc,
    NextPaydayEstimate? estimate,
    Account account,
    double amount,
  ) async {
    final date = _purchaseDate;
    final isPlan = _installment;
    final isToday = _isToday;

    setState(() {
      _isSavingPlanned = true;
      _heldCalc = calc;
      _heldEstimate = estimate;
    });
    try {
      var status = TransactionSaveStatus.saved;
      if (isPlan) {
        await _addPaymentPlan(date, amount);
      } else {
        final categories =
            ref.read(categoriesProvider).valueOrNull ?? defaultCategoriesList;
        final category = categories.firstWhere(
          (c) => c.name.toLowerCase() == 'shopping',
          orElse: () => categories.first,
        );
        status = await ref
            .read(transactionMutatorProvider)
            .addExpense(
              accountId: account.id,
              categoryId: category.id,
              categoryName: category.name,
              amount: _centavos(amount),
              description: _itemName,
              spentAt: date,
              isPlanned: true,
            );
      }
      if (!mounted) return;
      setState(() {
        _isSavingPlanned = false;
        _plannedSaved = true;
      });
      final when = isToday ? 'today' : DateFormat('MMM d').format(date);
      KasyabaToast.showSuccess(
        context,
        status == TransactionSaveStatus.queued
            ? 'Saved on this device. It will sync later.'
            : isPlan
            ? '$_tenureMonths payments added to your plan'
            : 'Planned for $when',
        subtitle: isPlan
            ? 'In Plan, under Bills. The first is due $when.'
            : isToday
            ? 'Home will ask you to confirm once you have paid.'
            : null,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSavingPlanned = false;
        _heldCalc = null;
      });
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(
          e,
          fallback: isPlan
              ? 'Could not add the payment plan.'
              : 'Could not add the planned expense.',
        ),
      );
    }
  }

  Future<void> _remindOnPayday(SafeToSpendCalculation calc) async {
    final day = calc.nextPayday;
    final when = DateTime(day.year, day.month, day.day, 9);
    final label = DateFormat('MMM d').format(day);
    final scheduled = await NotificationService.instance.scheduleOneOff(
      id: NotificationService.notificationIdFor(
        'kasya_check_${_itemName.toLowerCase()}',
      ),
      title: 'KasyaBa? check again',
      body: '$_itemName · ${CurrencyFormatter.format(_price)}',
      when: when,
    );
    if (!mounted) return;
    if (scheduled) {
      KasyabaToast.showSuccess(context, 'Reminder set for $label, 9:00 AM');
    } else {
      KasyabaToast.showError(
        context,
        'Could not set a reminder. Check that notifications are allowed.',
      );
    }
  }

  // ── Shared pieces ──────────────────────────────────────────────────

  TextStyle _display(double size) => GoogleFonts.bricolageGrotesque(
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: context.kColors.textPrimary,
  );

  TextStyle _strong(double size) => GoogleFonts.dmSans(
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: context.kColors.textPrimary,
    fontFeatures: CurrencyFormatter.tabularFigures,
  );

  TextStyle _muted(double size) => GoogleFonts.dmSans(
    fontSize: size,
    height: 1.4,
    color: context.kColors.textSecondary,
  );

  Color _verdictColor(KasyaVerdict verdict) => switch (verdict) {
    KasyaVerdict.kasya => context.kColors.success,
    KasyaVerdict.medyoKasya => context.kColors.warning,
    KasyaVerdict.hindiKasya => context.kColors.danger,
  };

  String _verdictTitle(KasyaVerdict verdict) => switch (verdict) {
    KasyaVerdict.kasya => 'Kasya.',
    KasyaVerdict.medyoKasya => 'Medyo Kasya.',
    KasyaVerdict.hindiKasya => 'Hindi Kasya.',
  };

  String _verdictBadge(KasyaVerdict verdict) => switch (verdict) {
    KasyaVerdict.kasya => 'Yes',
    KasyaVerdict.medyoKasya => 'Tight',
    KasyaVerdict.hindiKasya => 'Not yet',
  };

  String _verdictMessage(
    KasyaCheck check,
    InstallmentComparison? plan,
    NextPaydayEstimate? later,
  ) {
    final money = later == null
        ? 'your safe to spend until your next pay'
        : 'the estimated safe to spend from that pay';
    final firstPayment = plan == null
        ? ''
        : ' Your first payment $_onDate is ${CurrencyFormatter.format(check.costToday)}.';
    return switch (check.verdict) {
      KasyaVerdict.kasya =>
        'It uses 50% or less of $money.$firstPayment',
      KasyaVerdict.medyoKasya =>
        'You can buy it, but it uses more than half of $money.$firstPayment',
      KasyaVerdict.hindiKasya =>
        check.percentUsed == null
            ? 'Nothing is safe to spend until your next pay.$firstPayment'
            : 'This is more than $money, so you would run short.$firstPayment',
    };
  }

  /// The date the check is about. It is changed on the screen before.
  Widget _buildDateTag() {
    final colors = context.kColors;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: colors.textSecondary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        _isToday ? 'Today' : DateFormat('MMM d').format(_purchaseDate),
        key: const ValueKey('kasya-result-date'),
        style: _strong(12),
      ),
    );
  }

  Widget _buildEstimatePanel(NextPaydayEstimate estimate) {
    final following = DateFormat('MMM d').format(estimate.followingPayday);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Estimate for your next pay', style: _strong(14.5)),
          _line('Expected pay', estimate.paycheck),
          _line('Bills after it, to $following', -estimate.bills),
          if (estimate.plannedExpenses > 0)
            _line('Planned expenses', -estimate.plannedExpenses),
          _line('Goal savings', -estimate.goalSavings),
          if (estimate.shortfall > 0)
            _line('Shortfall before your next pay', -estimate.shortfall),
          _line('Estimated safe money', estimate.safeCash),
          const SizedBox(height: 4),
          Text(
            'This assumes you are paid as expected. Money left over from before your next pay is not counted, and your spending can still change.',
            style: _muted(12),
          ),
          if (estimate.billsMayBeIncomplete)
            Text(
              'Bills near the end of this period may not be listed yet.',
              style: _muted(12).copyWith(color: context.kColors.warning),
            ),
        ],
      ),
    );
  }

  Widget _line(String label, double amount) =>
      _textLine(label, CurrencyFormatter.format(amount));

  Widget _textLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        // A long label wraps; the amount keeps its place on the right.
        Expanded(child: Text(label, style: _muted(13.5))),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: _strong(14)),
          ),
        ),
      ],
    ),
  );

  Widget _fieldShell({
    required String label,
    required Widget child,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    final colors = context.kColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          children: [
            SizedBox(width: 48, child: Text(label, style: _muted(13))),
            const SizedBox(width: 8),
            Expanded(child: child),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  final Color? borderColor;

  const _Panel({required this.child, this.borderColor});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor ?? colors.cardBorder),
      ),
      child: child,
    );
  }
}

class _CircleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _CircleButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      label: label,
      child: SpringTouch(
        scaleDown: 0.9,
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.card,
            shape: BoxShape.circle,
            border: Border.all(color: colors.cardBorder),
          ),
          child: Icon(icon, size: 22, color: colors.textPrimary),
        ),
      ),
    );
  }
}

class _Segments extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  const _Segments({
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AppHaptics.selectionClick();
                  onSelected(i);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected
                        ? colors.primaryButton
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    labels[i],
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: i == selected
                          ? colors.onPrimaryButton
                          : colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "History: Your checks", with a dot for each kind of verdict that has one.
class _HistoryLink extends StatelessWidget {
  final List<KasyaHistoryEntry> entries;
  final VoidCallback onTap;

  const _HistoryLink({required this.entries, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final seen = {for (final e in entries) e.verdict};
    return Semantics(
      button: true,
      label: 'History, your checks',
      child: SpringTouch(
        key: const ValueKey('kasya-history-link'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.canvas.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.history_rounded,
                  size: 22,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'History',
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'Your checks',
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              for (final v in KasyaVerdict.values)
                if (seen.contains(v))
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: verdictColorOf(context, v),
                      shape: BoxShape.circle,
                    ),
                  ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
