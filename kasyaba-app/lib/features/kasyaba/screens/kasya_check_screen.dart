import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/kasya_history_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/bill_schedule.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/kasya_verdict.dart';
import '../../../core/utils/savings_check.dart';
import '../../../core/utils/split_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../savings/screens/create_goal_screen.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import '../data/purchase_presets.dart';
import '../widgets/quick_picks.dart';
import 'kasya_history_screen.dart';

const String kasyaCheckRoute = '/planning/check';

/// Opens the KasyaBa? purchase check.
void openKasyaCheck(BuildContext context) => context.push(kasyaCheckRoute);

/// Months offered with one tap; any other number is typed under "Others".
const List<int> _tenureOptions = [3, 6, 12];

/// Plans the tip may suggest, shortest first.
const List<int> _tipOptions = [3, 6, 12, 24];

const int _maxMonths = 60;

enum _Stage { input, checking, result }

/// KasyaBa?: type a price, then see whether your Personal spending or Savings
/// covers it. Money for bills is never counted.
/// Percent used = price ÷ that part on that day × 100. A monthly installment is
/// also compared with what goes to the part each month.
class KasyaCheckScreen extends ConsumerStatefulWidget {
  const KasyaCheckScreen({super.key, this.again});

  /// A check from History, filled in so it can be tried again.
  final KasyaHistoryEntry? again;

  @override
  ConsumerState<KasyaCheckScreen> createState() => _KasyaCheckScreenState();
}

/// The figures one check is worked out from.
class _Figures {
  const _Figures({
    required this.split,
    required this.part,
    required this.now,
    required this.planned,
    required this.running,
  });

  final SplitSummary split;

  /// The part the purchase would come out of.
  final SplitPart part;

  /// In the part today, less bills already due from it.
  final double now;

  /// Planned purchases from the part that have not happened yet.
  final List<TransactionEntry> planned;

  /// Next month's monthly payments from the part.
  final List<BillItem> running;

  double get installments => monthlyBillsIn(running, _nextMonth);

  DateTime get _nextMonth => addMonthsClamped(split.today, 1);

  int get payday => split.plan!.payday;

  SavingsOutlook outlookOn(DateTime date) => SavingsOutlook(
    now: now,
    planned: planned
        .where((p) => !p.date.isAfter(date))
        .fold(0.0, (sum, p) => sum + p.amount),
    // A monthly payment already taken from the part uses its share of every
    // coming payday, until its last one.
    monthly: freeEachMonth,
    paydays: paydaysThrough(split.today, date, payday),
    freed: freedByEndedPlans(split.today, date, payday, [
      for (final bill in running) (amount: bill.amount, endsOn: bill.endsOn),
    ]),
  );

  /// What a new monthly payment has to fit into.
  double get freeEachMonth => part.amount - installments;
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
  bool _otherTenure = false;
  final _monthsController = TextEditingController();

  /// The part chosen to pay from; Personal spending until another is tapped.
  String? _fromKey;
  bool _isSavingPlanned = false;
  bool _plannedSaved = false;

  /// The current result is already in History.
  bool _recorded = false;

  /// The figures shown when the plan was saved. Saving it takes that money,
  /// which must not count the same purchase twice on this result.
  _Figures? _held;

  /// The two date questions, answered before checking so the answer and what
  /// gets saved use the same dates. A single purchase is today until another
  /// day is chosen. A payment plan has no date until the user picks one.
  DateTime? _buyDate;
  DateTime? _firstDueDate;

  @override
  void initState() {
    super.initState();
    _checking =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1800),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _stage = _Stage.result);
          }
        });
    _fill(widget.again);
  }

  void _fill(KasyaHistoryEntry? entry) {
    if (entry == null) return;
    if (entry.item != 'This purchase') _itemController.text = entry.item;
    _amountController.text = percentText(entry.amount);
    _installment = entry.isInstallment;
    _fromKey = entry.partKey;
    if (entry.months case final months?) _chooseMonths(months);
    if (entry.interest case final rate?) {
      _interestController.text = percentText(rate);
    }
    final day = _dayOf(entry.date);
    if (!day.isBefore(_today)) {
      if (_installment) {
        _firstDueDate = day;
      } else {
        _buyDate = day;
      }
    }
  }

  void _chooseMonths(int months) {
    _otherTenure = !_tenureOptions.contains(months);
    if (_otherTenure) {
      _monthsController.text = '$months';
    } else {
      _tenureMonths = months;
    }
  }

  /// The months of the plan being checked; 0 until "Others" has a number.
  int get _months => _otherTenure
      ? int.tryParse(_monthsController.text.trim()) ?? 0
      : _tenureMonths;

  bool get _monthsReady => _months >= 2 && _months <= _maxMonths;

  @override
  void dispose() {
    _checking.dispose();
    _amountController.dispose();
    _itemController.dispose();
    _interestController.dispose();
    _monthsController.dispose();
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

  /// A purchase or a first payment can be anywhere in the next 12 months.
  DateTime get _lastDate => addMonthsClamped(_today, 12);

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
      lastDate: _lastDate,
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
      _chooseMonths(months);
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

  void _startCheck() {
    AppHaptics.mediumImpact();
    FocusScope.of(context).unfocus();
    _plannedSaved = false;
    _recorded = false;
    _held = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _stage = _Stage.result);
      return;
    }
    setState(() => _stage = _Stage.checking);
    _checking.forward(from: 0);
  }

  void _backToInput() {
    _held = null;
    _recorded = false;
    _checking.stop();
    setState(() => _stage = _Stage.input);
  }

  /// Opened from the KasyaBa? tab, not pushed from another page.
  bool get _isTabRoot =>
      widget.again == null &&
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
  void _record(KasyaVerdict verdict, String partKey) {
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
      partKey: partKey,
      months: _installment ? _months : null,
      interest: _installment && _interestRate > 0 ? _interestRate : null,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(kasyaHistoryProvider.notifier).add(entry));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final splitAsync = ref.watch(allocationProvider);
    final billsAsync = ref.watch(billsProvider);
    final plannedAsync = ref.watch(plannedTransactionsProvider);

    final inputs = <AsyncValue<Object?>>[splitAsync, billsAsync, plannedAsync];
    // A verdict built on missing data would treat it as ₱0, so every input
    // must be present before a check can run.
    final hasError = inputs.any((v) => v.hasError && !v.hasValue);
    final isReady = !hasError && inputs.every((v) => v.hasValue);

    final split = splitAsync.valueOrNull;
    // Personal spending first, so it is the one chosen to begin with.
    final choices = [?split?.partOfKind(kWants), ?split?.savings];
    final part =
        choices.where((p) => p.key == _fromKey).firstOrNull ??
        choices.firstOrNull;
    _Figures? figures;
    if (isReady && split!.isConfigured && part != null) {
      figures = _Figures(
        split: split,
        part: part,
        now: part.left,
        planned: [
          for (final p in plannedAsync.requireValue)
            if (p.isExpense && p.bucketKey == part.key) p,
        ],
        running: [
          for (final bill in billsAsync.requireValue)
            if (bill.bucketKey == part.key &&
                bill.status.trim().toLowerCase() != 'cancelled' &&
                bill.dueDate.year == addMonthsClamped(_today, 1).year &&
                bill.dueDate.month == addMonthsClamped(_today, 1).month)
              bill,
        ],
      );
    }

    // A bill without an amount would count as ₱0, so no check is given.
    final missingBills = ref.watch(missingBillAmountsProvider);

    final Widget body;
    final shown = _held ?? figures;
    if (_stage == _Stage.checking) {
      body = _buildChecking(shown?.part.name ?? 'Savings');
    } else if (_stage == _Stage.result && shown != null) {
      body = _buildResult(shown);
    } else {
      body = _buildInput(
        figures,
        choices: choices,
        part: part,
        hasError: hasError,
        needsSetup: split != null && !split.isConfigured,
        missingBills: missingBills.length,
      );
    }

    return PopScope(
      canPop: _stage == _Stage.input,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToInput();
      },
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: KasyabaBackground(child: SafeArea(bottom: false, child: body)),
      ),
    );
  }

  // ── Input ──────────────────────────────────────────────────────────

  Widget _buildInput(
    _Figures? figures, {
    required List<SplitPart> choices,
    required SplitPart? part,
    required bool hasError,
    required bool needsSetup,
    required int missingBills,
  }) {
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
            // This is the KasyaBa? tab itself, so there is nowhere to go back.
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
                  Text(
                    'Check a purchase before you buy it.',
                    style: _muted(13),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('How much is it?', textAlign: TextAlign.center, style: _muted(13)),
        _buildAmountField(),
        // No verdict while typing: it is given only by "Check it".
        const SizedBox(height: 14),
        if (hasError) ...[
          const SizedBox(height: 8),
          Text(
            'Your numbers could not be loaded. Reconnect and try again.',
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.danger),
          ),
        ],
        if (needsSetup) ...[
          const SizedBox(height: 8),
          Text(
            'Set up your monthly split first, so there is money to check.',
            key: const ValueKey('kasya-needs-setup'),
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.warning),
          ),
          TextButton(
            onPressed: () => context.push('/setup'),
            child: Text('Set up my split', style: _strong(14)),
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
          label: 'Item name',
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
        if (choices.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text('From', style: _strong(14)),
          ),
          _Segments(
            key: const ValueKey('kasya-from'),
            labels: [for (final p in choices) p.name],
            selected: choices.indexOf(part!),
            onSelected: (i) => setState(() {
              _fromKey = choices[i].key;
              _plannedSaved = false;
            }),
          ),
          if (figures != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 6),
              child: Text(
                '${CurrencyFormatter.format(figures.now)} in ${part.name} now',
                key: const ValueKey('kasya-from-left'),
                style: _muted(13),
              ),
            ),
        ],
        const SizedBox(height: 12),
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
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: !_otherTenure && _tenureMonths == months,
                    child: CategoryChoicePill(
                      label: '${months}m',
                      isSelected: !_otherTenure && _tenureMonths == months,
                      onTap: () => setState(() => _chooseMonths(months)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _otherTenure,
                  child: CategoryChoicePill(
                    label: 'Others',
                    isSelected: _otherTenure,
                    onTap: () => setState(() => _otherTenure = true),
                  ),
                ),
              ),
            ],
          ),
          if (_otherTenure) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('kasya-months'),
              controller: _monthsController,
              autofocus: _monthsController.text.isEmpty,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              onChanged: (_) => setState(() {}),
              style: _strong(14),
              decoration: InputDecoration(
                isDense: true,
                labelText: 'How many months? (2 to $_maxMonths)',
                labelStyle: _muted(12),
              ),
            ),
          ],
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
              figures != null &&
                  price > 0 &&
                  !_needsDate &&
                  (!_installment || _monthsReady) &&
                  missingBills == 0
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
          style: style.copyWith(color: isEmpty ? colors.textSecondary : null),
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
                keyboardType: kAmountKeyboard,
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

  Widget _buildChecking(String name) {
    final colors = context.kColors;
    final steps = [
      'What is in your $name',
      'Payments already from $name',
      'Planned purchases',
      'What goes to $name each month',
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
              'Checked on your device. Money for your bills is never counted.',
              textAlign: TextAlign.center,
              style: _muted(12),
            ),
          ],
        );
      },
    );
  }

  // ── Result ─────────────────────────────────────────────────────────

  Widget _buildResult(_Figures figures) {
    final colors = context.kColors;
    final price = _price;
    final name = figures.part.name;
    final plan = _installment ? _installmentFor(_months) : null;
    final cost = plan?.monthlyInstallment ?? price;
    final outlook = figures.outlookOn(_purchaseDate);
    final check = KasyaCheck(costToday: cost, safeCash: outlook.available);
    final room = figures.freeEachMonth;

    // Installments also have to fit what goes to Savings each month.
    final verdict = plan == null
        ? check.verdict
        : lowerVerdict(check.verdict, roomVerdict(cost, room));

    _record(verdict, figures.part.key);

    // The shortest installment plan that would turn a stretch into "Kasya".
    int? tipMonths;
    double? tipMonthly;
    if (plan == null && verdict != KasyaVerdict.kasya) {
      for (final months in _tipOptions) {
        final monthly = _installmentFor(months).monthlyInstallment;
        final first = KasyaCheck(
          costToday: monthly,
          safeCash: outlook.available,
        );
        if (first.verdict == KasyaVerdict.kasya &&
            roomVerdict(monthly, room) == KasyaVerdict.kasya) {
          tipMonths = months;
          tipMonthly = monthly;
          break;
        }
      }
    }

    // When it does not fit yet, the payday when it would.
    final more = plan == null ? outlook.morePaydaysFor(price) : 0;
    final String? enoughOn = more == null || more == 0
        ? null
        : DateFormat(
            'MMM d',
          ).format(paydayAfter(_purchaseDate, figures.payday, more));

    final money = _isToday
        ? 'your $name'
        : 'your $name by ${DateFormat('MMM d').format(_purchaseDate)}';
    final String message;
    if (plan != null && verdict != check.verdict) {
      message =
          'The first payment fits $money, but ${CurrencyFormatter.format(cost)} a month is too much of the ${CurrencyFormatter.format(room < 0 ? 0 : room)} that goes to $name each month.';
    } else {
      message = switch (check.verdict) {
        KasyaVerdict.kasya => 'It uses 50% or less of $money.',
        KasyaVerdict.medyoKasya =>
          'You can buy it, but it uses more than half of $money.',
        KasyaVerdict.hindiKasya when enoughOn != null =>
          'Not yet. ${figures.part.isSavings ? 'Keep saving' : 'Leave it unspent'} and you would have enough on $enoughOn, after $more more ${more == 1 ? 'payday' : 'paydays'}.',
        KasyaVerdict.hindiKasya => 'This is more than $money.',
      };
    }

    final verdictColor = _verdictColor(verdict);
    final payday = DateFormat('MMM d').format(figures.split.periodEnd);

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
                    Text('From $name', style: _muted(13)),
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
                  FormulaExamples.kasyaVerdict(
                    check,
                    subject: plan == null
                        ? 'price of $_itemName'
                        : 'first payment for $_itemName',
                    from: name,
                  ),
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
              Text(
                message,
                key: const ValueKey('kasya-message'),
                style: _muted(14),
              ),
              if (!figures.split.isPaid) ...[
                const SizedBox(height: 6),
                Text(
                  'This month’s pay is not confirmed yet, so its $name share is not counted.',
                  style: _muted(12.5),
                ),
              ],
              Divider(height: 24, color: colors.divider),
              _line(
                _isToday
                    ? 'In $name now'
                    : 'In $name by ${DateFormat('MMM d').format(_purchaseDate)}',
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
        const SizedBox(height: 18),
        Text('Payment details', style: _strong(17)),
        const SizedBox(height: 8),
        ..._paymentDetails(figures, check, plan),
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
        if (plan == null) ...[
          PillButton(
            label: _plannedSaved
                ? 'Added as planned purchase'
                : 'Plan to buy it from $name',
            height: 54,
            onPressed: _isSavingPlanned || _plannedSaved
                ? null
                : () => _addPlanned(figures, check.costToday),
          ),
          const SizedBox(height: 10),
        ],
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
          onPressed: () => _remindOnPayday(figures.split.periodEnd),
        ),
      ],
    );
  }

  /// What is paid and when, and for a plan what each month leaves in the part.
  List<Widget> _paymentDetails(
    _Figures figures,
    KasyaCheck check,
    InstallmentComparison? plan,
  ) {
    final colors = context.kColors;
    final name = figures.part.name;
    final when = _isToday ? 'Today' : DateFormat('MMM d').format(_purchaseDate);

    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        title.toUpperCase(),
        style: _muted(
          12,
        ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.8),
      ),
    );

    return [
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(
              plan == null
                  ? 'Pay in full'
                  : '${plan.tenureMonths} monthly payments',
            ),
            Text.rich(
              TextSpan(
                text: CurrencyFormatter.format(check.costToday),
                style: _display(28),
                children: [
                  TextSpan(
                    text: plan == null ? '' : '  a month',
                    style: _muted(14),
                  ),
                ],
              ),
              key: const ValueKey('kasya-payment-amount'),
            ),
            Divider(height: 24, color: colors.divider),
            if (plan == null) ...[
              _textLine('When', when),
              _line(
                'Left after buying',
                check.safeCashLeft,
                help: FormulaExamples.leftAfterBuying(check, from: name),
              ),
            ] else ...[
              _textLine('First payment', when),
              _textLine(
                'Last payment',
                DateFormat('MMM yyyy').format(
                  addMonthsClamped(_purchaseDate, plan.tenureMonths - 1),
                ),
              ),
              if (plan.totalInterest > 0)
                _line(
                  'Total interest',
                  plan.totalInterest,
                  help: FormulaExamples.totalInterest(plan),
                ),
              _line(
                'Total you pay',
                plan.totalCost,
                help: FormulaExamples.installmentMonthly(plan),
              ),
            ],
          ],
        ),
      ),
      if (plan != null) ...[
        const SizedBox(height: 10),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('Every month after'),
              _line('Goes to $name', figures.part.amount),
              if (figures.installments > 0)
                _line('Payments already from it', -figures.installments),
              _line('This payment', -plan.monthlyInstallment),
              Divider(height: 16, color: colors.divider),
              _line(
                'Left each month',
                (CurrencyFormatter.toCentavos(figures.freeEachMonth) -
                        CurrencyFormatter.toCentavos(plan.monthlyInstallment)) /
                    100,
              ),
            ],
          ),
        ),
      ],
    ];
  }

  static double _centavos(double amount) => (amount * 100).round() / 100;

  /// Saves the purchase on the date chosen before checking. Nothing leaves the
  /// part now: it stays planned until it is confirmed.
  Future<void> _addPlanned(_Figures figures, double amount) async {
    final date = _purchaseDate;
    final isToday = _isToday;
    final partKey = figures.part.key;

    setState(() {
      _isSavingPlanned = true;
      _held = figures;
    });
    try {
      final categories =
          ref.read(categoriesProvider).valueOrNull ?? defaultCategoriesList;
      final category = categories.firstWhere(
        (c) => c.name.toLowerCase() == 'shopping',
        orElse: () => categories.first,
      );
      final status = await ref
          .read(transactionMutatorProvider)
          .addExpense(
            bucketKey: partKey,
            categoryId: category.id,
            categoryName: category.name,
            amount: _centavos(amount),
            description: _itemName,
            spentAt: date,
            isPlanned: true,
          );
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
            : 'Planned for $when',
        subtitle: isToday
            ? 'Home will ask you to confirm once you have paid.'
            : null,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSavingPlanned = false;
        _held = null;
      });
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not add the planned purchase.',
        ),
      );
    }
  }

  Future<void> _remindOnPayday(DateTime day) async {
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

  Widget _line(String label, double amount, {Widget? help}) =>
      _textLine(label, CurrencyFormatter.format(amount), help: help);

  Widget _textLine(String label, String value, {Widget? help}) => Padding(
    padding: EdgeInsets.symmetric(vertical: help == null ? 7 : 0),
    child: Row(
      children: [
        // A long label wraps; the amount keeps its place on the right.
        Expanded(child: Text(label, style: _muted(13.5))),
        ?help,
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
            SizedBox(width: 68, child: Text(label, style: _muted(13))),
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
    super.key,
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
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected
                        ? colors.primaryButton
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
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
              Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
