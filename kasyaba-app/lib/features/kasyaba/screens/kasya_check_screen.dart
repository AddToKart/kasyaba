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
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/bill_schedule.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/kasya_verdict.dart';
import '../../../core/utils/next_payday_estimate.dart';
import '../../../shared/widgets/account_picker_sheet.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../savings/screens/create_goal_screen.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import '../widgets/coming_months_panel.dart';
import '../widgets/kasya_calculation_dialog.dart';
import '../data/purchase_presets.dart';
import '../widgets/quick_picks.dart';

const String kasyaCheckRoute = '/planning/check';

/// Opens the KasyaBa? purchase check, filled in with [preset] if one is given.
void openKasyaCheck(BuildContext context, {PurchasePreset? preset}) =>
    context.push(kasyaCheckRoute, extra: preset);

const List<int> _tenureOptions = [3, 6, 12, 24];

enum _Stage { input, checking, result }

/// The 12-month check of a purchase, with what to tell the user about it.
typedef _LaterCheck = ({
  LaterMonths state,
  String? detail,

  /// Money runs short later even without the purchase.
  bool isShortAnyway,
});

/// KasyaBa?: type a price, then see whether it fits in today's safe cash.
/// Everything is calculated on the device from the same inputs as the daily
/// safe-to-spend figure.
class KasyaCheckScreen extends ConsumerStatefulWidget {
  /// The quick pick to start with. Its name and price can still be changed.
  final PurchasePreset? preset;

  const KasyaCheckScreen({super.key, this.preset});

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

  /// The figures shown when the planned expense was saved. Saving it reserves
  /// that money, which must not count the same purchase twice on this result.
  DailySafeSpendCalculation? _heldCalc;
  NextPaydayEstimate? _heldEstimate;

  /// The 12-month answer shown when saving, for the purchase it was about.
  ({ProjectionQuery query, _LaterCheck check})? _heldLater;

  /// The two date questions, answered before checking so the forecast and what
  /// gets saved use the same dates. A single purchase is today until another
  /// day is chosen. A payment plan has no date until the user picks one.
  DateTime? _buyDate;
  DateTime? _firstDueDate;

  /// Goal delays and a safer date, from the server's spending-habit math.
  Future<PurchaseCheckResult?>? _outlook;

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
    final preset = widget.preset;
    if (preset != null) _usePreset(preset);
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
    DailySafeSpendCalculation calc,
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

  InstallmentComparison _installmentFor(
    int months,
    DailySafeSpendCalculation calc,
  ) => calculateInstallmentComparison(
    purchaseAmount: _price,
    tenureMonths: months,
    monthlyInterestRatePercent: _interestRate,
    currentBalance: calc.totalLiquidBalance,
    daysUntilPayday: calc.daysUntilPayday,
  );

  /// [amount] against today's money, or against [paycheck] when it is paid
  /// from that one.
  KasyaCheck _checkOn(
    double amount,
    DailySafeSpendCalculation calc,
    double buffer,
    NextPaydayEstimate? paycheck,
  ) => KasyaCheck(
    costToday: amount,
    safeCash: paycheck?.safeCash ?? calc.numerator,
    daysUntilPayday: paycheck?.days ?? calc.daysUntilPayday,
    safetyBuffer: buffer,
  );

  void _startCheck() {
    AppHaptics.mediumImpact();
    FocusScope.of(context).unfocus();
    _plannedSaved = false;
    _heldCalc = null;
    _heldEstimate = null;
    _heldLater = null;
    _outlook = _loadOutlook();
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _stage = _Stage.result);
      return;
    }
    setState(() => _stage = _Stage.checking);
    _checking.forward(from: 0);
  }

  Future<PurchaseCheckResult?> _loadOutlook() async {
    if (!ref.read(isOnlineProvider)) return null;
    try {
      return await ref
          .read(transactionMutatorProvider)
          .evaluatePurchaseCheck(
            itemTitle: _itemName,
            amount: (_price * 100).round() / 100,
          );
    } catch (_) {
      return null;
    }
  }

  void _backToInput() {
    _heldCalc = null;
    _heldLater = null;
    _checking.stop();
    setState(() => _stage = _Stage.input);
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/planning');
    }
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

    DailySafeSpendCalculation? calc;
    if (isReady) {
      calc = calculateDailySafeSpend(
        totalLiquidBalance: adjustedLiquidBalance(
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
    final buffer = profileAsync.valueOrNull?.minimumBalanceThreshold ?? 0;
    final estimate = calc == null
        ? null
        : estimateNextPayday(
            current: calc,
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

    final Widget body;
    if (_stage == _Stage.checking) {
      // Asked now, so the answer is usually in by the time the result shows.
      if (calc != null && ref.watch(isOnlineProvider)) {
        final plan = _installment ? _installmentFor(_tenureMonths, calc) : null;
        ref.watch(projectionProvider(_comingMonthsQuery(plan, _price)));
      }
      body = _buildChecking(calc);
    } else if (_stage == _Stage.result && (_heldCalc ?? calc) != null) {
      body = _buildResult(
        (_heldCalc ?? calc)!,
        _heldCalc == null ? estimate : _heldEstimate,
        buffer,
        account,
      );
    } else {
      body = _buildInput(calc, estimate, buffer, account, accounts, hasError);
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
    DailySafeSpendCalculation? calc,
    NextPaydayEstimate? estimate,
    double buffer,
    Account? account,
    List<Account> accounts,
    bool hasError,
  ) {
    final colors = context.kColors;
    final price = _price;

    final paycheck = calc == null ? null : _paycheckFor(calc, estimate);
    KasyaCheck? preview;
    if (calc != null && price > 0 && !_needsDate) {
      final cost = _installment
          ? _installmentFor(_tenureMonths, calc).monthlyInstallment
          : price;
      preview = _checkOn(cost, calc, buffer, paycheck);
    }
    // What the preview is measured against.
    final span = paycheck == null
        ? 'Until payday'
        : 'From ${DateFormat('MMM d').format(paycheck.payday)} pay';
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
            _CircleButton(
              icon: Icons.arrow_back_rounded,
              label: 'Back',
              onTap: _leave,
            ),
            const SizedBox(width: 12),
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
        const SizedBox(height: 4),
        SizedBox(
          height: 20,
          // A plan is not judged until it has a date to judge it by.
          child: _needsDate && price > 0
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Choose the first due date below to check it.',
                    style: _muted(13),
                  ),
                )
              : preview == null
              ? null
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      Icon(
                        Icons.circle,
                        size: 9,
                        color: _verdictColor(preview.verdict),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        preview.shareUsed == null
                            ? '$span: ${_verdictShort(preview.verdict)} · no safe cash left'
                            : '$span: ${_verdictShort(preview.verdict)} · uses ${(preview.shareUsed! * 100).round()}% of safe money',
                        style: _muted(13),
                      ),
                    ],
                  ),
                ),
        ),
        if (hasError) ...[
          const SizedBox(height: 8),
          Text(
            'Live account data is unavailable. Reconnect and try again.',
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.danger),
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
          onPressed: calc != null && price > 0 && !_needsDate
              ? _startCheck
              : null,
          height: 54,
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
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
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

  Widget _buildChecking(DailySafeSpendCalculation? calc) {
    final colors = context.kColors;
    final payday = calc == null
        ? 'payday'
        : DateFormat('MMM d').format(calc.nextPayday);
    final steps = [
      'Your balance and accounts',
      'Bills due before $payday',
      'Your safety buffer',
      'Goals and set-asides',
      'Comparing ways to pay',
    ];

    // Shorter phones get smaller circles and tighter spacing, so the note at
    // the bottom is not left under the bottom bar.
    final isShort = MediaQuery.sizeOf(context).height < 820;
    final ring = isShort ? 164.0 : 230.0;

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
                      (ring * 186 / 230, 0.65),
                      (ring * 140 / 230, 1.0),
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
                      width: 88,
                      height: 88,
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
                      width: 50,
                      height: 52,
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
              ref.read(isOnlineProvider)
                  ? 'Money until payday is checked on your device. Our server checks the next 12 months and your goal timing, using the item name, price and payment plan.'
                  : 'Money until payday is checked on your device. Checking the months after it needs a connection.',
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
    DailySafeSpendCalculation calc,
    NextPaydayEstimate? estimate,
    double buffer,
    Account? account,
  ) {
    final colors = context.kColors;
    final price = _price;
    final plan = _installment ? _installmentFor(_tenureMonths, calc) : null;
    final cost = plan?.monthlyInstallment ?? price;
    // The chosen date decides which safe money the price is compared with.
    final later = _paycheckFor(calc, estimate);
    KasyaCheck checkOn(double amount) => _checkOn(amount, calc, buffer, later);
    final check = checkOn(cost);
    final payday = DateFormat('MMM d').format(calc.nextPayday);

    // The shortest installment plan that would turn a stretch into "Kasya".
    int? tipMonths;
    double? tipMonthly;
    // Offered only while the date is one a payment plan can start on.
    if (plan == null &&
        check.verdict != KasyaVerdict.kasya &&
        !_purchaseDate.isAfter(_lastDate(isPlan: true))) {
      for (final months in _tenureOptions) {
        final monthly = _installmentFor(months, calc).monthlyInstallment;
        if (checkOn(monthly).verdict == KasyaVerdict.kasya) {
          tipMonths = months;
          tipMonthly = monthly;
          break;
        }
      }
    }

    // Once saved, the purchase is part of the records, so checking again
    // would count it twice. The answer from before saving is kept.
    final isOnline = ref.watch(isOnlineProvider);
    final isSaved = _plannedSaved || _isSavingPlanned;
    final showsOutlook = isOnline && !isSaved;
    final comingQuery = _comingMonthsQuery(plan, price);
    final held = _heldLater;
    final _LaterCheck laterCheck;
    if (held != null && held.query == comingQuery) {
      laterCheck = held.check;
    } else if (isSaved) {
      laterCheck = (
        state: LaterMonths.unknown,
        detail: null,
        isShortAnyway: false,
      );
    } else if (!isOnline) {
      laterCheck = (
        state: LaterMonths.unknown,
        detail:
            'This answer only covers money until payday. Checking the months after it needs a connection.',
        isShortAnyway: false,
      );
    } else {
      laterCheck = _laterCheck(
        ref.watch(projectionProvider(comingQuery)),
        // Asked only when something does not fit, to tell why.
        () => ref.watch(
          projectionProvider(
            projectionQuery(
              excludedAccountIds: ref.watch(excludedAccountsProvider),
            ),
          ),
        ),
      );
    }
    // Null while the coming months are still being checked.
    final verdict = overallVerdict(check.verdict, laterCheck.state);
    final verdictColor = verdict == null
        ? colors.textSecondary
        : _verdictColor(verdict);
    final doesNotFitLater = laterCheck.state == LaterMonths.doNotFit;
    final String message;
    if (verdict == null) {
      message = 'Checking whether the months after payday fit too.';
    } else if (verdict != check.verdict) {
      final paid = plan == null ? 'The price' : 'The first payment';
      final fits = later == null
          ? 'your safe money until payday'
          : 'the estimate from your next paycheck';
      message = laterCheck.isShortAnyway
          ? '$paid fits $fits, but your coming months are short even without it.'
          : '$paid fits $fits, but the months after it do not.';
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
                      verdict == null ? 'Checking…' : _verdictTitle(verdict),
                      style: _display(28).copyWith(color: verdictColor),
                    ),
                  ),
                  if (verdict != null)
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
              if (doesNotFitLater && laterCheck.detail != null) ...[
                const SizedBox(height: 10),
                Row(
                  key: const ValueKey('kasya-later-warning'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: colors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        showsOutlook
                            ? '${laterCheck.detail} See the next 12 months below.'
                            : laterCheck.detail!,
                        style: _strong(13).copyWith(color: colors.danger),
                      ),
                    ),
                  ],
                ),
              ] else if (laterCheck.detail != null &&
                  check.verdict != KasyaVerdict.hindiKasya) ...[
                const SizedBox(height: 10),
                Text(
                  laterCheck.detail!,
                  key: const ValueKey('kasya-later-note'),
                  style: _muted(12.5),
                ),
              ],
              Divider(height: 24, color: colors.divider),
              _line(
                later == null
                    ? 'Safe money until $payday'
                    : 'Estimated safe money from $payday',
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
                    'This costs ${CurrencyFormatter.format(check.costToday)}',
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
        // The payday estimate leaves out money already held, so it cannot
        // say whether the buffer would be touched.
        if (later == null && check.dipsIntoBuffer) ...[
          const SizedBox(height: 10),
          _Panel(
            borderColor: colors.warning,
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: colors.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'This leaves less than your ${CurrencyFormatter.format(buffer)} safety buffer.',
                    style: _muted(13),
                  ),
                ),
              ],
            ),
          ),
        ],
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
              ],
              _line('Safe money left', check.safeCashLeft),
              _textLine(
                'Safe per day',
                '${CurrencyFormatter.format(check.safePerDayBefore)} → ${CurrencyFormatter.format(check.safePerDayAfter)}',
              ),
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
        if (_outlook != null) _buildOutlook(check),
        if (showsOutlook) ...[
          const SizedBox(height: 10),
          ComingMonthsPanel(
            key: ValueKey((_installment, _tenureMonths, _purchaseDate)),
            installments: plan == null ? null : _tenureMonths,
            query: comingQuery,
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
                  (plan != null && !isOnline) ||
                  verdict == null
              ? null
              : () => _addPlannedExpense(
                  calc,
                  estimate,
                  account,
                  check.costToday,
                  (query: comingQuery, check: laterCheck),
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

  _LaterCheck _laterCheck(
    AsyncValue<Projection> coming,
    AsyncValue<Projection> Function() withoutPurchase,
  ) {
    const checking = (
      state: LaterMonths.checking,
      detail: null,
      isShortAnyway: false,
    );
    final data = coming.valueOrNull;
    if (data == null) {
      if (!coming.hasError) return checking;
      return (
        state: LaterMonths.unknown,
        detail: coming.error is ProjectionUnavailable
            ? 'This answer only covers money until payday. The 12-month check is not available yet.'
            : 'This answer only covers money until payday. The months after it could not be checked.',
        isShortAnyway: false,
      );
    }
    final problem = _shortfall(data);
    if (problem == null) {
      return (state: LaterMonths.fits, detail: null, isShortAnyway: false);
    }
    final base = withoutPurchase();
    // Waited for, so the explanation does not change while being read.
    if (!base.hasValue && !base.hasError) return checking;
    final shortAnyway = base.valueOrNull?.firstShortfallOn;
    return (
      state: LaterMonths.doNotFit,
      detail: _explain(data, problem, shortAnyway),
      isShortAnyway: shortAnyway != null,
    );
  }

  /// [problem], noting when money is short even without the purchase.
  String _explain(Projection coming, String problem, DateTime? shortAnyway) {
    if (shortAnyway == null) return problem;
    final date = DateFormat('MMM d, yyyy').format(shortAnyway);
    // The same day either way, with no payment of its own to point to.
    final isSameDay =
        shortAnyway == coming.firstShortfallOn &&
        coming.installmentPayments.every((payment) => payment.isCovered);
    return isSameDay
        ? 'Money may run short on $date, even without this purchase.'
        : '$problem Even without this purchase, money may run short on $date.';
  }

  /// What does not fit in the coming months, or null when everything does.
  String? _shortfall(Projection coming) {
    String day(DateTime date) => DateFormat('MMM d, yyyy').format(date);
    final uncovered = coming.installmentPayments
        .where((payment) => !payment.isCovered)
        .firstOrNull;
    if (uncovered != null) {
      return 'Payment ${uncovered.number} on ${day(uncovered.date)} would leave you ${CurrencyFormatter.format(-uncovered.balanceAfter)} short.';
    }
    final shortOn = coming.firstShortfallOn;
    if (shortOn == null) return null;
    return 'Counting this purchase, money may run short on ${day(shortOn)}.';
  }

  /// The same purchase the verdict is about, spread over the coming months.
  ProjectionQuery _comingMonthsQuery(InstallmentComparison? plan, double price) {
    final excluded = ref.read(excludedAccountsProvider);
    // Left out for today, which is what the server assumes.
    final date = _isToday ? null : _purchaseDate;
    return plan == null
        ? projectionQuery(
            excludedAccountIds: excluded,
            purchaseAmount: _centavos(price),
            purchaseDate: date,
          )
        : projectionQuery(
            excludedAccountIds: excluded,
            installmentMonthly: _centavos(plan.monthlyInstallment),
            installmentCount: _tenureMonths,
            installmentStart: date,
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

  Widget _buildOutlook(KasyaCheck check) {
    return FutureBuilder<PurchaseCheckResult?>(
      future: _outlook,
      builder: (context, snapshot) {
        final result = snapshot.data;
        final List<Widget> lines;
        if (snapshot.connectionState != ConnectionState.done) {
          lines = [Text('Checking your goals and timing…', style: _muted(13))];
        } else if (result == null) {
          lines = [
            Text(
              'Goal delays and a safer date need a connection.',
              style: _muted(13),
            ),
          ];
        } else if (result.dailySurplus <= 0) {
          lines = [
            Text(
              'Goal delays and a safer date cannot be estimated yet: your records show no regular surplus.',
              style: _muted(13),
            ),
          ];
        } else {
          final safeDate = DateTime.tryParse(result.earliestSafeBuyDate ?? '');
          final delayed = result.goalImpacts
              .where((goal) => goal.delayDays > 0)
              .toList();
          lines = [
            if (delayed.isEmpty)
              Text('No active savings goals to delay.', style: _muted(13)),
            for (final goal in delayed)
              Text(
                '${goal.goalName}: about ${goal.delayDays} ${goal.delayDays == 1 ? 'day' : 'days'} later'
                '${_newDate(goal.delayedTargetDate)}',
                style: _muted(13),
              ),
            // The server's date follows its own rule, so it is shown only
            // beside today's verdict.
            if (safeDate != null &&
                _isToday &&
                check.verdict != KasyaVerdict.kasya)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'A safer date to buy: about ${DateFormat('MMM d, yyyy').format(safeDate)}, keeping your bills and safety buffer.',
                  style: _strong(13),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Estimates for paying the full price, from your recent saving rate of ${CurrencyFormatter.format(result.dailySurplus)} a day.',
                style: _muted(11.5),
              ),
            ),
          ];
        }

        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('If you buy it', style: _strong(14.5)),
                const SizedBox(height: 6),
                ...lines,
              ],
            ),
          ),
        );
      },
    );
  }

  String _newDate(String? raw) {
    final date = DateTime.tryParse(raw ?? '');
    return date == null ? '' : ' (about ${DateFormat('MMM d, yyyy').format(date)})';
  }

  /// Saves the purchase on the date chosen before checking. Nothing leaves the
  /// balance now: a single purchase stays planned until it is confirmed, and a
  /// payment plan becomes bills to pay.
  Future<void> _addPlannedExpense(
    DailySafeSpendCalculation calc,
    NextPaydayEstimate? estimate,
    Account account,
    double amount,
    ({ProjectionQuery query, _LaterCheck check}) answer,
  ) async {
    final date = _purchaseDate;
    final isPlan = _installment;
    final isToday = _isToday;

    setState(() {
      _isSavingPlanned = true;
      _heldCalc = calc;
      _heldEstimate = estimate;
      _heldLater = answer;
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
        _heldLater = null;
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

  Future<void> _remindOnPayday(DailySafeSpendCalculation calc) async {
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

  String _verdictShort(KasyaVerdict verdict) => switch (verdict) {
    KasyaVerdict.kasya => 'Kasya',
    KasyaVerdict.medyoKasya => 'Medyo kasya',
    KasyaVerdict.hindiKasya => 'Hindi kasya',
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
        ? 'your safe money until payday'
        : 'the estimated safe money from that paycheck';
    final firstPayment = plan == null
        ? ''
        : ' Your first payment $_onDate is ${CurrencyFormatter.format(check.costToday)}.';
    return switch (check.verdict) {
      KasyaVerdict.kasya =>
        'It takes no more than half of $money.$firstPayment',
      KasyaVerdict.medyoKasya =>
        'You can buy it, but it takes more than half of $money.$firstPayment',
      KasyaVerdict.hindiKasya =>
        'This is more than $money, so you would run short.$firstPayment',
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
          Text('Estimate for your next paycheck', style: _strong(14.5)),
          _line('Expected paycheck', estimate.paycheck),
          _line('Bills after it, to $following', -estimate.bills),
          if (estimate.plannedExpenses > 0)
            _line('Planned expenses', -estimate.plannedExpenses),
          _line('Goal savings', -estimate.goalSavings),
          if (estimate.shortfall > 0)
            _line('Shortfall before payday', -estimate.shortfall),
          _line('Estimated safe money', estimate.safeCash),
          const SizedBox(height: 4),
          Text(
            'This assumes you are paid as expected. Money left over from before payday is not counted, and your spending can still change.',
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
