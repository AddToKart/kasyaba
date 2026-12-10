import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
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
import '../data/purchase_presets.dart';
import '../widgets/kasya_sheets.dart';
import '../widgets/quick_picks.dart';
import 'kasya_history_screen.dart';

const String kasyaCheckRoute = '/planning/check';

/// Opens the KasyaBa? purchase check.
void openKasyaCheck(BuildContext context) => context.push(kasyaCheckRoute);

/// Months offered with one tap; any other number is typed under "Other".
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

  /// A check from History: its result is shown again.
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
  late final AnimationController _checking;

  _Stage _stage = _Stage.input;
  bool _installment = false;
  int _months = 3;

  /// The part chosen to pay from; Personal spending until another is chosen.
  String? _fromKey;

  /// The current result is already in History.
  bool _recorded = false;

  /// The day of the purchase or the first payment; today until chosen.
  DateTime? _date;

  /// The quick pick the item came from.
  String? _category;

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

  /// Opens a check from History on its result, worked out with today's money.
  void _fill(KasyaHistoryEntry? entry) {
    if (entry == null) return;
    if (entry.item != 'This purchase') _itemController.text = entry.item;
    _amountController.text = NumberFormat(
      '#,##0.##',
      'en_US',
    ).format(entry.amount);
    _installment = entry.isInstallment;
    _fromKey = entry.partKey;
    _months = entry.months ?? _months;
    _date = _dayOf(entry.date);
    _stage = _Stage.result;
    // It is in History already.
    _recorded = true;
  }

  @override
  void dispose() {
    _checking.dispose();
    _amountController.dispose();
    _itemController.dispose();
    super.dispose();
  }

  void _usePreset(PurchasePreset preset) {
    _itemController.text = preset.name;
    _amountController.text = NumberFormat(
      '#,##0',
      'en_US',
    ).format(preset.price);
    _category = kPurchasePresets
        .firstWhere((c) => c.items.contains(preset))
        .name;
  }

  double get _price =>
      double.tryParse(_amountController.text.replaceAll(',', '')) ?? 0;

  static DateTime _dayOf(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime get _today => _dayOf(DateTime.now());

  /// A purchase or a first payment can be anywhere in the next 12 months.
  DateTime get _lastDate => addMonthsClamped(_today, 12);

  /// The date being checked, kept from slipping into the past.
  DateTime get _purchaseDate {
    final chosen = _date;
    if (chosen == null || !chosen.isAfter(_today)) return _today;
    return chosen;
  }

  bool get _isToday => _purchaseDate == _today;

  /// "today", or "on Dec 15".
  String get _onDate =>
      _isToday ? 'today' : 'on ${DateFormat('MMM d').format(_purchaseDate)}';

  Future<void> _pickDate() async {
    AppHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    final picked = await showDatePicker(
      context: context,
      // Short, so the calendar's heading fits a small phone.
      helpText: _installment ? 'First installment due' : 'Purchase date',
      initialDate: _purchaseDate,
      firstDate: _today,
      lastDate: _lastDate,
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) setState(() => _date = _dayOf(picked));
  }

  Future<void> _editName() async {
    AppHaptics.selectionClick();
    final name = await askItemName(context, _itemController.text);
    if (name == null || !mounted) return;
    setState(() {
      if (name != _itemController.text) _category = null;
      _itemController.text = name;
    });
  }

  Future<void> _askOtherMonths() async {
    AppHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    final months = await askMonths(
      context,
      max: _maxMonths,
      initial: _tenureOptions.contains(_months) ? null : _months,
    );
    if (months != null && mounted) setState(() => _months = months);
  }

  /// The tip's payment plan.
  void _tryPlan(int months) => setState(() {
    _installment = true;
    _months = months;
  });

  String get _itemName {
    final text = _itemController.text.trim();
    return text.isEmpty ? 'This purchase' : text;
  }

  InstallmentComparison _installmentFor(int months) =>
      calculateInstallmentComparison(
        purchaseAmount: _price,
        tenureMonths: months,
        monthlyInterestRatePercent: 0,
      );

  void _startCheck() {
    AppHaptics.mediumImpact();
    FocusScope.of(context).unfocus();
    _recorded = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _stage = _Stage.result);
      return;
    }
    setState(() => _stage = _Stage.checking);
    _checking.forward(from: 0);
  }

  void _backToInput() {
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
    if (_stage == _Stage.checking) {
      body = _buildChecking(figures?.part.name ?? 'Savings');
    } else if (_stage == _Stage.result &&
        figures != null &&
        missingBills.isEmpty) {
      body = _buildResult(figures);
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
    final name = _itemController.text.trim();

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
            Flexible(child: Text('KasyaBa?', style: _display(30))),
            IconButton(
              key: const ValueKey('kasya-help'),
              tooltip: 'What is KasyaBa?',
              onPressed: () => showKasyaHelp(
                context,
                spending: choices.firstOrNull?.name ?? kWantsName,
                savings: choices.lastOrNull?.name ?? 'Savings',
              ),
              icon: Icon(
                Icons.help_outline_rounded,
                size: 20,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('How much is it?', textAlign: TextAlign.center, style: _muted(14)),
        const SizedBox(height: 4),
        _buildAmountField(),
        Center(
          child: TextButton(
            key: const ValueKey('kasya-item'),
            onPressed: _editName,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (name.isEmpty) ...[
                  Icon(
                    Icons.edit_outlined,
                    size: 15,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    name.isEmpty ? 'Add a name' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: name.isEmpty
                        ? _muted(14).copyWith(
                            decoration: TextDecoration.underline,
                            decorationColor: colors.textSecondary,
                          )
                        : _strong(16),
                  ),
                ),
                if (name.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.edit_outlined,
                    size: 15,
                    color: colors.textSecondary,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // One tap fills in a common purchase.
        QuickPicks(
          selected: _category,
          onPick: (preset) => setState(() => _usePreset(preset)),
        ),
        const SizedBox(height: 14),
        _Segments(
          labels: const ['Pay in full', 'Installment'],
          selected: _installment ? 1 : 0,
          onSelected: (i) => setState(() => _installment = i == 1),
        ),
        if (_installment) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              for (final months in _tenureOptions) ...[
                Expanded(
                  child: _MonthChip(
                    label: '$months mos',
                    selected: _months == months,
                    onTap: () => setState(() => _months = months),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _MonthChip(
                  // A typed number shows on the chip that asked for it.
                  label: _tenureOptions.contains(_months)
                      ? 'Other'
                      : '$_months mos',
                  selected: !_tenureOptions.contains(_months),
                  onTap: _askOtherMonths,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (part != null) ...[
          _SettingRow(
            icon: Icons.account_balance_wallet_outlined,
            label: 'Pay from',
            value: part.name,
            valueKey: const ValueKey('kasya-from'),
            onTap: () async {
              FocusScope.of(context).unfocus();
              final key = await pickPayFrom(
                context,
                parts: choices,
                selectedKey: part.key,
              );
              if (key != null && mounted) setState(() => _fromKey = key);
            },
          ),
          Divider(height: 1, color: colors.divider),
        ],
        _SettingRow(
          icon: Icons.calendar_today_outlined,
          label: 'Buying it',
          value: _isToday
              ? 'Today, ${DateFormat('MMM d').format(_purchaseDate)}'
              : DateFormat('EEE, MMM d, yyyy').format(_purchaseDate),
          valueKey: const ValueKey('kasya-date'),
          onTap: _pickDate,
        ),
        Divider(height: 1, color: colors.divider),
        if (hasError) ...[
          const SizedBox(height: 12),
          Text(
            'Your numbers could not be loaded. Reconnect and try again.',
            textAlign: TextAlign.center,
            style: _muted(13).copyWith(color: colors.danger),
          ),
        ],
        if (needsSetup) ...[
          const SizedBox(height: 12),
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
          const SizedBox(height: 12),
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
        const SizedBox(height: 22),
        PillButton(
          label: 'Check it',
          onPressed: figures != null && _price > 0 && missingBills == 0
              ? _startCheck
              : null,
          height: 56,
        ),
        const SizedBox(height: 10),
        Center(
          child: TextButton.icon(
            key: const ValueKey('kasya-history-link'),
            onPressed: () => context.push(kasyaHistoryRoute),
            icon: Icon(
              Icons.history_rounded,
              size: 17,
              color: colors.textSecondary,
            ),
            label: Text(
              'See past checks',
              style: _strong(13).copyWith(color: colors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }

  /// Typed with the phone's own number keyboard.
  Widget _buildAmountField() {
    final colors = context.kColors;
    final style = _display(52);
    final isEmpty = _amountController.text.isEmpty;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '₱',
          style: style.copyWith(color: isEmpty ? colors.textSecondary : null),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: IntrinsicWidth(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 36),
              child: TextField(
                key: const ValueKey('kasya-amount'),
                controller: _amountController,
                inputFormatters: [groupedAmountInputFormatter],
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
                  FormulaExamples.kasyaVerdict(check, from: name),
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

/// One of "3 mos", "6 mos", "12 mos" and "Other".
class _MonthChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MonthChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? colors.textPrimary.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? colors.textPrimary : colors.cardBorder,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Pay from Personal spending ... Change": the whole row opens the choice.
class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Key valueKey;
  final VoidCallback onTap;

  const _SettingRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueKey,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final muted = GoogleFonts.dmSans(fontSize: 14, color: colors.textSecondary);
    final strong = GoogleFonts.dmSans(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 16),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Wrap(
                spacing: 6,
                children: [
                  Text(label, style: muted),
                  Text(value, key: valueKey, style: strong),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('Change', style: strong.copyWith(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
