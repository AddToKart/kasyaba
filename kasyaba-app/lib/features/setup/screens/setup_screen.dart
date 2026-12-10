import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/category_resolver.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/split_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../tour/tour.dart';
import '../../transactions/widgets/category_picker_sheet.dart'
    show CategoryChoicePill;
import '../widgets/setup_widgets.dart';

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
  'Load and data',
  'Internet',
  'Subscriptions',
  'Org fees',
];

enum _Page { who, income, bills, split, done, review }

class _Bill {
  _Bill({
    this.templateId,
    required this.name,
    required this.amount,
    required this.day,
  });

  /// Set for a bill already saved.
  final String? templateId;
  String name;
  double amount;
  int day;
}

class _Part {
  _Part({
    required this.key,
    required this.name,
    required this.kind,
    String percent = '',
    List<String> categoryIds = const [],
    this.note = '',
  }) : percent = TextEditingController(text: percent),
       categoryIds = {...categoryIds};

  final String key;
  String name;
  final String kind;

  /// Where savings are kept, in the user's words.
  String note;
  final TextEditingController percent;
  final Set<String> categoryIds;

  double get value => double.tryParse(percent.text.trim()) ?? 0;
  bool get isRemovable => kind == kCustom;
}

/// Quick setup after sign-up, and "Edit my setup" from Profile. Nothing is
/// saved until the last page.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.editing = false});

  final bool editing;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late final List<_Page> _pages = widget.editing
      ? const [_Page.income, _Page.bills, _Page.split, _Page.review]
      : const [_Page.who, _Page.income, _Page.bills, _Page.split, _Page.done];

  int _index = 0;
  IncomeType? _incomeType;
  final _income = TextEditingController();
  int _payday = 30;
  final List<_Bill> _bills = [];
  final List<_Part> _parts = [
    _Part(key: 'needs', name: 'Bills', kind: kNeeds),
    _Part(key: 'savings', name: 'Savings', kind: kSavings),
    _Part(key: 'wants', name: 'Extras', kind: kWants),
  ];

  /// What the first test builds called these parts.
  static const _oldNames = {'Needs': 'Bills', 'Wants': 'Extras'};

  /// Bills already due this month that were not paid yet.
  final Set<int> _stillUnpaid = {};
  bool _gotPaid = false;
  bool _startNow = false;
  bool _loading = false;
  bool _saving = false;

  // What was saved before, when editing.
  SplitSummary? _before;
  List<_Bill> _savedBills = const [];

  /// Weekly, every-2-weeks and one-time bills, as a monthly figure. They are
  /// changed in Plan, but Bills still has to cover them.
  double _otherBills = 0;

  @override
  void initState() {
    super.initState();
    if (widget.editing) {
      _loading = true;
      _load();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Someone who already had an account has bills to bring along.
        if (ref.read(needsOnboardingProvider)) {
          _askIsItForYou();
        } else {
          _bringBills();
        }
      });
    }
  }

  Future<void> _bringBills() async {
    try {
      final templates = await _templates();
      if (mounted) setState(() => _readBills(templates));
    } catch (_) {
      // They can still be added by hand.
    }
  }

  static double _aMonth(double amount, int timesAYear) =>
      (CurrencyFormatter.toCentavos(amount) * timesAYear + 11) ~/ 12 / 100;

  void _readBills(List<Map<String, dynamic>> templates) {
    _bills.clear();
    _otherBills = 0;
    for (final t in templates) {
      final amount = double.tryParse(t['defaultAmount']?.toString() ?? '') ?? 0;
      switch (t['recurrence']) {
        case 'monthly':
          final starts = DateTime.tryParse(t['startsOn']?.toString() ?? '');
          _bills.add(
            _Bill(
              templateId: t['id'].toString(),
              name: t['name'].toString(),
              amount: amount,
              day: (t['dayOfMonth'] as num?)?.toInt() ?? starts?.day ?? 1,
            ),
          );
        // A year of them over twelve months, rounded up to the centavo.
        case 'weekly':
          _otherBills += _aMonth(amount, 52);
        case 'biweekly':
          _otherBills += _aMonth(amount, 26);
      }
    }
  }

  @override
  void dispose() {
    _income.dispose();
    for (final part in _parts) {
      part.percent.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final summary = await ref.read(allocationProvider.future);
      final templates = await _templates();
      if (!mounted) return;
      final plan = summary.pending ?? summary.plan;
      setState(() {
        _before = summary;
        if (plan != null) {
          _income.text = _plain(plan.monthlyIncome);
          _payday = plan.payday;
          for (final part in _parts) {
            part.percent.dispose();
          }
          _parts
            ..clear()
            ..addAll([
              for (final p in plan.parts)
                _Part(
                  key: p.key,
                  name: _oldNames[p.name] ?? p.name,
                  kind: p.kind,
                  percent: percentText(p.percent),
                  categoryIds: p.categoryIds,
                  note: p.note,
                ),
            ]);
        }
        _readBills(templates);
        _savedBills = [
          for (final b in _bills)
            _Bill(
              templateId: b.templateId,
              name: b.name,
              amount: b.amount,
              day: b.day,
            ),
        ];
        _startNow = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not load your setup.'),
      );
      context.pop();
    }
  }

  Future<List<Map<String, dynamic>>> _templates() async {
    final response = await ref.read(dioProvider).get('/bill-templates');
    final raw = response.data['data'];
    if (raw is! List) return const [];
    // A plan paid from Savings is not one of the bills Bills has to cover.
    return [
      for (final t in raw)
        if ((t as Map)['bucketKey'] == null) t.cast<String, dynamic>(),
    ];
  }

  static String _plain(double value) =>
      NumberFormat('#,##0.##', 'en_US').format(value);

  double get _pay =>
      double.tryParse(_income.text.replaceAll(',', '').trim()) ?? 0;

  double get _billsTotal =>
      _bills.fold(_otherBills, (sum, b) => sum + b.amount);

  double get _needsMinimum => percentNeeded(_pay, _billsTotal);

  double get _total => totalPercent(_parts.map((p) => p.value));

  _Part get _needs => _parts.firstWhere((p) => p.kind == kNeeds);
  _Part get _savings => _parts.firstWhere((p) => p.kind == kSavings);

  bool get _splitReady => _total == 100 && _savings.value > 0;

  _Page get _page => _pages[_index];

  bool get _canContinue => switch (_page) {
    _Page.who => _incomeType != null,
    _Page.income => _pay > 0,
    _Page.bills => _billsTotal <= _pay,
    _Page.split => _splitReady,
    _ => true,
  };

  void _goTo(int index) {
    FocusScope.of(context).unfocus();
    setState(() {
      _index = index;
      if (_page == _Page.split) _fillNeeds();
    });
  }

  /// Bills come first: their part is exactly what the listed bills take.
  void _fillNeeds() => _needs.percent.text = percentText(_needsMinimum);

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _lastPayday => lastPaydayOn(_today, _payday);

  /// This bill's due date in the pay period under way.
  DateTime _dueThisPeriod(_Bill bill) => nextDayOfMonth(_lastPayday, bill.day);

  List<int> get _alreadyDue => [
    for (var i = 0; i < _bills.length; i++)
      if (_dueThisPeriod(_bills[i]).isBefore(_today)) i,
  ];

  /// Each part's share of the pay, to the centavo.
  List<double> get _amounts => splitPay(_pay, [
    for (final p in _parts) (kind: p.kind, percent: p.value),
  ]);

  List<SplitPart> get _splitParts => [
    for (final (i, p) in _parts.indexed)
      SplitPart(
        key: p.key,
        name: p.name,
        kind: p.kind,
        percent: p.value,
        categoryIds: p.categoryIds.toList(),
        note: p.note,
        amount: _amounts[i],
      ),
  ];

  // ── Saving ───────────────────────────────────────────────────────

  Future<void> _run(Future<void> Function() save) async {
    setState(() => _saving = true);
    try {
      await save();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not save your setup. Check your connection.',
        ),
      );
    }
  }

  Future<void> _finish() => _run(() async {
    final mutator = ref.read(transactionMutatorProvider);
    final actions = ref.read(splitActionsProvider);
    if (_incomeType != null) {
      await mutator.updateProfile(incomeType: _incomeType!.name);
    }
    await actions.savePlan(
      monthlyIncome: _pay,
      payday: _payday,
      parts: _splitParts,
    );

    // Names already saved are skipped, so trying again adds nothing twice.
    final saved = {
      for (final t in await _templates()) t['name'].toString().toLowerCase(),
    };
    for (final bill in _bills) {
      if (saved.contains(bill.name.toLowerCase())) continue;
      await mutator.addBill(
        name: bill.name,
        amount: bill.amount,
        startsOn: _dueThisPeriod(bill),
      );
    }
    final paid = [
      for (final i in _alreadyDue)
        if (!_stillUnpaid.contains(i)) _bills[i],
    ];
    if (paid.isNotEmpty) {
      ref.invalidate(billsProvider);
      final instances = await ref.read(billsProvider.future);
      for (final bill in paid) {
        final due = _dueThisPeriod(bill);
        final match = instances.where(
          (b) =>
              b.status != 'paid' &&
              b.name.toLowerCase() == bill.name.toLowerCase() &&
              b.dueDate.year == due.year &&
              b.dueDate.month == due.month &&
              b.dueDate.day == due.day,
        );
        if (match.isNotEmpty) {
          await mutator.markBillPaid(billId: match.first.id);
        }
      }
    }
    if (_gotPaid) await actions.confirmPay(amount: _pay);

    final userId = ref.read(authProvider).userId;
    final onboarding = ref.read(onboardingProvider.notifier);
    if (userId != null) {
      await onboarding.saveAnswers(
        userId: userId,
        incomeType: _incomeType?.name,
        bills: [for (final bill in _bills) bill.name],
      );
    }
    ref.invalidate(onboardingBillsProvider);
    ref.invalidate(incomeTypeProvider);
    final firstRun = ref.read(needsOnboardingProvider);
    if (firstRun) {
      // The tour ends with the "You are all set" message.
      ref.read(tourStepProvider.notifier).state = 0;
      await onboarding.complete();
    } else if (mounted) {
      context.go('/dashboard');
    }
  });

  Future<void> _saveChanges() => _run(() async {
    final mutator = ref.read(transactionMutatorProvider);
    final dio = ref.read(dioProvider);
    await ref
        .read(splitActionsProvider)
        .savePlan(
          monthlyIncome: _pay,
          payday: _payday,
          parts: _splitParts,
          startNow: _startNow,
        );
    final kept = {for (final b in _bills) b.templateId};
    for (final old in _savedBills) {
      if (!kept.contains(old.templateId)) {
        await dio.post('/bill-templates/${old.templateId}/archive');
      }
    }
    for (final bill in _bills) {
      if (bill.templateId == null) {
        await mutator.addBill(
          name: bill.name,
          amount: bill.amount,
          startsOn: nextDayOfMonth(_today, bill.day),
        );
        continue;
      }
      final old = _savedBills.firstWhere(
        (b) => b.templateId == bill.templateId,
      );
      if (old.name == bill.name &&
          old.amount == bill.amount &&
          old.day == bill.day) {
        continue;
      }
      await dio.patch(
        '/bill-templates/${bill.templateId}',
        data: {
          'name': bill.name,
          'defaultAmount': bill.amount.toStringAsFixed(2),
          'dayOfMonth': bill.day,
        },
      );
    }
    ref.invalidate(billsProvider);
    mutator.refreshMoney();
    if (!mounted) return;
    KasyabaToast.showSuccess(
      context,
      _startNow
          ? 'Your setup is saved.'
          : 'Saved. The new split starts on your next payday.',
    );
    context.pop();
  });

  // ── Frame ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    if (_loading) {
      return Scaffold(
        backgroundColor: colors.canvas,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final steps = widget.editing ? 3 : 4;

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_index - 1);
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
                  SetupHeader(
                    label: widget.editing ? 'EDIT MY SETUP' : 'QUICK SETUP',
                    page: _index >= steps ? steps - 1 : _index,
                    pages: _page == _Page.review ? 0 : steps,
                    onBack: _saving
                        ? null
                        : _index > 0
                        ? () => _goTo(_index - 1)
                        : widget.editing
                        ? () => context.pop()
                        : null,
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: ListView(
                      key: ValueKey(_page),
                      children: switch (_page) {
                        _Page.who => _whoPage(),
                        _Page.income => _incomePage(),
                        _Page.bills => _billsPage(),
                        _Page.split => _splitPage(),
                        _Page.done => _donePage(),
                        _Page.review => _reviewPage(),
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  ..._footer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _footer() {
    final colors = context.kColors;
    final String label;
    final VoidCallback? action;
    switch (_page) {
      case _Page.done:
        label = 'Open my dashboard';
        action = _finish;
      case _Page.review:
        label = 'Save changes';
        action = _saveChanges;
      case _Page.split:
        label = widget.editing ? 'Review changes' : 'Finish setup';
        action = _canContinue ? () => _goTo(_index + 1) : null;
      default:
        label = 'Continue';
        action = _canContinue ? () => _goTo(_index + 1) : null;
    }
    final blocked = _page == _Page.split && !_canContinue;
    return [
      PillButton(
        label: label,
        isLoading: _saving,
        onPressed: _saving ? null : action,
      ),
      if (_page == _Page.done)
        TextButton(
          onPressed: _saving ? null : () => _goTo(0),
          child: Text('Edit my answers', style: setupStrong(context, 14)),
        ),
      const SizedBox(height: 8),
      Text(
        blocked
            ? 'Make the total 100% to continue.'
            : 'Calculated on your device. Your numbers stay yours.',
        textAlign: TextAlign.center,
        style: setupMuted(
          context,
          12,
        ).copyWith(color: blocked ? colors.danger : null),
      ),
    ];
  }

  String? get _step => switch (_page) {
    _Page.who => 'QUESTION 1 OF 4',
    _Page.done => 'ALL DONE',
    _Page.review => null,
    _ => 'STEP ${_index + 1} OF ${widget.editing ? 3 : 4}',
  };

  TextStyle _overline() => setupMuted(
    context,
    12,
  ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2);

  List<Widget> _title(String title, String subtitle) => [
    if (_step case final step?) ...[
      Text(step, style: _overline()),
      const SizedBox(height: 8),
    ],
    Text(title, style: setupDisplay(context, 30)),
    const SizedBox(height: 8),
    Text(subtitle, style: setupMuted(context, 15)),
    const SizedBox(height: 22),
  ];

  // ── Who ──────────────────────────────────────────────────────────

  List<Widget> _whoPage() => [
    ..._title('How does your money come in?', 'Pick the one that fits you.'),
    _who(IncomeType.salary, Icons.work_outline_rounded, 'Employee'),
    _who(IncomeType.allowance, Icons.school_outlined, 'Student'),
    _who(IncomeType.other, Icons.autorenew_rounded, 'Prefer not to say'),
  ];

  Widget _who(IncomeType type, IconData icon, String title) {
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
            setState(() => _incomeType = type);
          },
          child: SetupCard(
            padding: const EdgeInsets.all(18),
            borderColor: selected ? colors.textPrimary : null,
            child: Row(
              children: [
                Icon(icon, color: colors.textPrimary),
                const SizedBox(width: 14),
                Expanded(child: Text(title, style: setupStrong(context, 16))),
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

  // ── Monthly pay ──────────────────────────────────────────────────

  String get _payWord =>
      _incomeType == IncomeType.allowance ? 'allowance' : 'pay';

  List<Widget> _incomePage() {
    final colors = context.kColors;
    return [
      ..._title(
        'How much do you get in a month?',
        'Put your total $_payWord for one month. If you get paid daily or '
            'weekly, add it up first.',
      ),
      TextField(
        key: const ValueKey('setup-monthly-pay'),
        controller: _income,
        inputFormatters: [currencyAmountInputFormatter],
        keyboardType: kAmountKeyboard,
        onChanged: (_) => setState(() {}),
        style: setupDisplay(context, 30),
        decoration: InputDecoration(
          labelText: 'Monthly pay',
          prefixText: '₱ ',
          prefixStyle: setupDisplay(context, 30),
          hintText: '0',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      ),
      const SizedBox(height: 12),
      InkWell(
        key: const ValueKey('setup-pay-guide'),
        borderRadius: BorderRadius.circular(24),
        onTap: () => showMonthlyPayGuide(context),
        child: SetupCard(
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, color: colors.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Not paid monthly?', style: setupStrong(context, 15)),
                    Text(
                      'Check here how to compute your monthly pay.',
                      style: setupMuted(context, 13),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.textMuted),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      Text(
        'Which day of the month do you get it?',
        style: setupStrong(context, 15),
      ),
      const SizedBox(height: 8),
      _dayField(
        const ValueKey('setup-payday'),
        _payday,
        (day) => setState(() => _payday = day),
      ),
      if (widget.editing) ...[
        const SizedBox(height: 14),
        Text('No change? Just tap Continue.', style: setupMuted(context, 13)),
      ],
    ];
  }

  Widget _dayField(Key key, int value, ValueChanged<int> onChanged) {
    return DropdownButtonFormField<int>(
      key: key,
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 320,
      style: setupStrong(context, 16),
      items: [
        for (var day = 1; day <= 31; day++)
          DropdownMenuItem(value: day, child: Text('Every ${ordinalDay(day)}')),
      ],
      onChanged: (day) {
        if (day != null) onChanged(day);
      },
    );
  }

  // ── Bills ────────────────────────────────────────────────────────

  static IconData _billIcon(String name) {
    final n = name.toLowerCase();
    if (n.contains('rent') || n.contains('dorm')) return Icons.home_outlined;
    if (n.contains('electric')) return Icons.bolt_outlined;
    if (n.contains('water')) return Icons.water_drop_outlined;
    if (n.contains('internet') || n.contains('wifi')) return Icons.wifi_rounded;
    if (n.contains('phone') || n.contains('load')) {
      return Icons.phone_iphone_rounded;
    }
    if (n.contains('tuition') || n.contains('school')) {
      return Icons.school_outlined;
    }
    return Icons.receipt_long_outlined;
  }

  List<Widget> _billsPage() {
    final colors = context.kColors;
    final total = _billsTotal;
    final share = _pay > 0 ? total / _pay : 0.0;
    final over = total > _pay;
    return [
      ..._title(
        'What are your monthly bills?',
        widget.editing
            ? 'Add, change, or remove a bill. The share for bills updates by '
                  'itself.'
            : 'List your bills first. You can edit them any time.',
      ),
      SetupCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            for (var i = 0; i < _bills.length; i++)
              ListTile(
                key: ValueKey('setup-bill-$i'),
                leading: Icon(_billIcon(_bills[i].name), color: colors.icon),
                title: Text(_bills[i].name, style: setupStrong(context, 15)),
                subtitle: Text(
                  'Every ${ordinalDay(_bills[i].day)}',
                  style: setupMuted(context, 12),
                ),
                trailing: Text(
                  CurrencyFormatter.format(_bills[i].amount),
                  style: setupStrong(context, 15),
                ),
                onTap: () => _editBill(i),
              ),
            TextButton.icon(
              key: const ValueKey('setup-add-bill'),
              onPressed: () => _editBill(null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add a bill'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SetupCard(
        borderColor: over ? colors.danger : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Total bills', style: setupMuted(context, 14)),
                ),
                const SizedBox(width: 8),
                // A large total shrinks to fit instead of running off.
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      CurrencyFormatter.format(total),
                      key: const ValueKey('setup-bills-total'),
                      style: setupDisplay(context, 22),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SplitBar(shares: [(colors.textPrimary, share.clamp(0, 1) * 100)]),
            const SizedBox(height: 8),
            Text(
              over
                  ? 'Your bills are more than your pay by '
                        '${CurrencyFormatter.format(total - _pay)}. Lower a '
                        'bill or check your monthly pay.'
                  : 'That is ${percentText(_needsMinimum)}% of your '
                        '${CurrencyFormatter.format(_pay)} pay.',
              style: setupMuted(
                context,
                13,
              ).copyWith(color: over ? colors.danger : null),
            ),
            if (_otherBills > 0)
              Text(
                'Includes ${CurrencyFormatter.format(_otherBills)} a month of '
                'weekly bills. Change those in Plan.',
                style: setupMuted(context, 12),
              ),
          ],
        ),
      ),
    ];
  }

  Future<void> _editBill(int? index) async {
    final existing = index == null ? null : _bills[index];
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BillSheet(
        bill: existing,
        suggestions: [
          for (final name
              in _incomeType == IncomeType.allowance
                  ? _studentBills
                  : _salaryBills)
            if (!_bills.any((b) => b != existing && b.name == name)) name,
        ],
        taken: {
          for (final b in _bills)
            if (b != existing) b.name.toLowerCase(),
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result is _Bill) {
        if (index == null) {
          _bills.add(result);
        } else {
          _bills[index] = result;
        }
      } else if (index != null) {
        _bills.removeAt(index);
      }
      _stillUnpaid.clear();
    });
  }

  // ── Split ────────────────────────────────────────────────────────

  List<(Color, double)> get _shares => [
    for (var i = 0; i < _parts.length; i++)
      (partColor(context, _parts[i].kind, i), _parts[i].value),
  ];

  /// "Your Bills went up to 66%." — what the locked part did.
  String get _splitIntro {
    final bills = _needs.name;
    final share = '${percentText(_needs.value)}%';
    final before = (_before?.pending ?? _before?.plan)?.parts
        .where((p) => p.isNeeds)
        .firstOrNull
        ?.percent;
    if (widget.editing) {
      final what = before == null || before == _needs.value
          ? 'Your $bills take $share.'
          : 'Your $bills went ${_needs.value > before ? 'up' : 'down'} to '
                '$share.';
      return '$what Fix ${_savings.name} or $_otherNames so the total is '
          '100%.';
    }
    return 'Your $bills take $share. Split the rest between ${_savings.name} '
        'and $_otherNames so the total is 100%.';
  }

  /// The parts besides Bills and Savings, as the sentences name them.
  String get _otherNames =>
      _parts.where((p) => p.kind == kWants).firstOrNull?.name ??
      'your other parts';

  List<Widget> _splitPage() {
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final others = [
      for (var i = 0; i < _parts.length; i++)
        if (_parts[i].kind != kNeeds) i,
    ];

    return [
      ..._title('Split what is left', _splitIntro),
      SplitBar(shares: _shares),
      const SizedBox(height: 14),
      _billsRow(),
      const SizedBox(height: 10),
      SetupCard(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        child: Column(
          children: [
            for (final (n, i) in others.indexed) ...[
              if (n > 0) Divider(height: 1, color: context.kColors.divider),
              _partRow(i),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
      _splitStatus(),
      if (_savings.value <= 0 && _savings.percent.text.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Savings is required. Set a percent for it.',
          style: setupMuted(
            context,
            13,
          ).copyWith(color: context.kColors.danger),
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('setup-add-part'),
          onPressed: _parts.length >= 8 ? null : _addPart,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a part'),
        ),
      ),
      if (categories.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('setup-tag-categories'),
            onPressed: _tagCategories,
            icon: const Icon(Icons.sell_outlined),
            label: const Text('Choose where each category comes from'),
          ),
        ),
      const SizedBox(height: 8),
      _savingsPlace(_savings),
      const SizedBox(height: 8),
      Text('Tap a part to rename it.', style: setupMuted(context, 12)),
    ];
  }

  Widget _dot(int index) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(
      color: partColor(context, _parts[index].kind, index),
      shape: BoxShape.circle,
    ),
  );

  void _removePart(_Part part) => setState(() {
    _parts.remove(part);
    // Disposed after this frame has let go of it.
    WidgetsBinding.instance.addPostFrameCallback((_) => part.percent.dispose());
  });

  /// A part's name and what it is for. Tapping renames it.
  Widget _partName(_Part part, {bool locked = false}) => InkWell(
    onTap: () => _renamePart(part),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                part.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: setupStrong(context, 15),
              ),
            ),
            // Beside the name, so every row's boxes stay in one line.
            if (part.isRemovable)
              Tooltip(
                message: 'Remove ${part.name}',
                child: InkResponse(
                  onTap: () => _removePart(part),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: context.kColors.textMuted,
                    ),
                  ),
                ),
              ),
            if (locked) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: context.kColors.textSecondary,
              ),
            ],
          ],
        ),
        Text(partPurpose(part.kind), style: setupMuted(context, 12)),
      ],
    ),
  );

  Widget _amountText(int index) => SizedBox(
    width: 88,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        CurrencyFormatter.format(_amounts[index]),
        key: ValueKey('setup-amount-${_parts[index].key}'),
        style: setupStrong(context, 15),
      ),
    ),
  );

  /// Bills is worked out from the bill list, so its percent cannot be typed.
  Widget _billsRow() {
    final index = _parts.indexOf(_needs);
    return SetupCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
        children: [
          _dot(index),
          const SizedBox(width: 12),
          Expanded(child: _partName(_needs, locked: true)),
          Text(
            '${percentText(_needs.value)}%',
            key: ValueKey('setup-percent-${_needs.key}'),
            style: setupMuted(context, 14),
          ),
          const SizedBox(width: 12),
          _amountText(index),
        ],
      ),
    );
  }

  Widget _partRow(int index) {
    final colors = context.kColors;
    final part = _parts[index];
    final over = _total > 100;
    OutlineInputBorder pill(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: color),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          _dot(index),
          const SizedBox(width: 12),
          Expanded(child: _partName(part)),
          SizedBox(
            width: 84,
            child: TextField(
              key: ValueKey('setup-percent-${part.key}'),
              controller: part.percent,
              // Beside the % sign, as one figure.
              textAlign: TextAlign.right,
              keyboardType: kAmountKeyboard,
              inputFormatters: [currencyAmountInputFormatter],
              onChanged: (_) => setState(() {}),
              style: setupStrong(context, 16),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                // Little side room, so "33.33" is never cut off.
                contentPadding: const EdgeInsets.fromLTRB(10, 12, 18, 12),
                hintText: '?',
                suffixText: '%',
                semanticCounterText: 'What percent?',
                enabledBorder: pill(over ? colors.danger : colors.cardBorder),
                focusedBorder: pill(over ? colors.danger : colors.textPrimary),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _amountText(index),
        ],
      ),
    );
  }

  /// ALL SET, OVER BY or what is still to be placed.
  Widget _splitStatus() {
    final colors = context.kColors;
    final total = _total;
    final over = total > 100;
    final done = total == 100;
    final allotted = _splitParts.fold<double>(0, (sum, p) => sum + p.amount);
    final tone = over
        ? colors.danger
        : done
        ? colors.success
        : colors.textPrimary;
    final gap = '${percentText((100 - total).abs())}%';
    final where = '${_savings.name} or $_otherNames';
    return SetupCard(
      borderColor: over || done ? tone : null,
      tint: over
          ? colors.dangerTint
          : done
          ? colors.successTint
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                over
                    ? 'OVER BY'
                    : done
                    ? 'ALL SET'
                    : 'REMAINING',
                style: _overline().copyWith(color: tone),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    done
                        ? '✓ 100%'
                        : '${CurrencyFormatter.format((_pay - allotted).abs())} ($gap)',
                    key: const ValueKey('setup-remaining'),
                    style: setupDisplay(context, 22).copyWith(color: tone),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SplitBar(
            shares: [(over ? colors.textPrimary : tone, total)],
            height: 6,
          ),
          const SizedBox(height: 10),
          Text(
            '${CurrencyFormatter.format(allotted)} out of ${CurrencyFormatter.format(_pay)}.'
            '${done
                ? ' Every peso has a place.'
                : over
                ? ' Lower $where by $gap so it adds up to 100%.'
                : ' Add $gap to $where so it adds up to 100%.'}',
            style: setupMuted(context, 13),
          ),
        ],
      ),
    );
  }

  static const _places = ['Bank', 'E-wallet', 'Cash'];

  /// Optional: where the savings are kept. It is a label, not an account.
  Widget _savingsPlace(_Part part) {
    final other = part.note.isNotEmpty && !_places.contains(part.note);
    return Padding(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Where do you keep your savings?',
            style: setupMuted(context, 12),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final place in _places)
                CategoryChoicePill(
                  key: ValueKey('savings-place-$place'),
                  label: place,
                  isSelected: part.note == place,
                  onTap: () => setState(
                    () => part.note = part.note == place ? '' : place,
                  ),
                ),
              CategoryChoicePill(
                key: const ValueKey('savings-place-other'),
                label: other ? part.note : 'Other',
                isSelected: other,
                onTap: () async {
                  final name = await _askName(
                    'Where do you keep it?',
                    other ? part.note : '',
                  );
                  if (name != null && mounted) {
                    setState(() => part.note = name);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Categories people commonly want, with the part each starts in.
  static const _categoryIdeas = {
    'Internet': kNeeds,
    'Water': kNeeds,
    'Phone': kWants,
    'Travel': kWants,
    'Motor': kWants,
  };

  /// Makes a category of the user's own and puts it in [part].
  Future<void> _addCategory(String name, _Part part) async {
    try {
      final id = await resolveCategoryId(
        dio: ref.read(dioProvider),
        categoryId: '',
        categoryName: name,
      );
      if (!mounted) return;
      setState(() {
        for (final p in _parts) {
          p.categoryIds.remove(id);
        }
        part.categoryIds.add(id);
      });
      ref.invalidate(categoriesProvider);
    } catch (e) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(e, fallback: 'Could not add the category.'),
        );
      }
    }
  }

  _Part _partOfCategory(Category category) {
    final key = partForCategory(
      tags: {for (final p in _parts) p.key: p.categoryIds.toList()},
      kinds: {for (final p in _parts) p.key: p.kind},
      categoryId: category.id,
      categoryName: category.name,
    );
    return _parts.firstWhere((p) => p.key == key);
  }

  Future<String?> _askName(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey('setup-part-name'),
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _addPart() async {
    final name = await _askName('Name the new part', '');
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      _parts.add(
        _Part(
          key: 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
          name: name,
          kind: kCustom,
        ),
      );
    });
  }

  Future<void> _renamePart(_Part part) async {
    final name = await _askName('Rename ${part.name}', part.name);
    if (name == null || name.isEmpty || !mounted) return;
    setState(() => part.name = name);
  }

  Future<void> _tagCategories() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // Watched, so a category added here shows up at once.
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, sheetRef, _) => StatefulBuilder(
          builder: (sheetContext, setSheet) {
            final categories =
                sheetRef.watch(categoriesProvider).valueOrNull ?? const [];
            final names = {for (final c in categories) c.name.toLowerCase()};
            return AppSheet(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Where each category comes from',
                    style: setupDisplay(sheetContext, 22),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'An expense is taken from the part its category is tagged to.',
                    style: setupMuted(sheetContext, 13),
                  ),
                  for (final category in categories)
                    if (isCategoryUuid(category.id)) ...[
                      const SizedBox(height: 14),
                      Text(category.name, style: setupStrong(sheetContext, 15)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final part in _parts)
                            CategoryChoicePill(
                              key: ValueKey('tag-${category.name}-${part.key}'),
                              label: part.name,
                              isSelected: _partOfCategory(category) == part,
                              onTap: () {
                                AppHaptics.selectionClick();
                                setSheet(() {
                                  for (final p in _parts) {
                                    p.categoryIds.remove(category.id);
                                  }
                                  part.categoryIds.add(category.id);
                                });
                                setState(() {});
                              },
                            ),
                        ],
                      ),
                    ],
                  const SizedBox(height: 18),
                  Text('Add a category', style: setupStrong(sheetContext, 15)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final idea in _categoryIdeas.entries)
                        if (!names.contains(idea.key.toLowerCase()))
                          CategoryChoicePill(
                            key: ValueKey('add-category-${idea.key}'),
                            label: '+ ${idea.key}',
                            isSelected: false,
                            onTap: () async {
                              await _addCategory(
                                idea.key,
                                _parts.firstWhere(
                                  (p) => p.kind == idea.value,
                                  orElse: () => _needs,
                                ),
                              );
                              if (sheetContext.mounted) setSheet(() {});
                            },
                          ),
                      CategoryChoicePill(
                        key: const ValueKey('add-category-other'),
                        label: '+ Something else',
                        isSelected: false,
                        onTap: () async {
                          final name = await _askName('Name the category', '');
                          if (name == null || name.isEmpty || !mounted) return;
                          await _addCategory(
                            name,
                            _parts.firstWhere(
                              (p) => p.kind == kWants,
                              orElse: () => _needs,
                            ),
                          );
                          if (sheetContext.mounted) setSheet(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  PillButton(
                    label: 'Done',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // ── All done ─────────────────────────────────────────────────────

  List<Widget> _donePage() {
    final firstName = (ref.watch(authProvider).displayName ?? '')
        .trim()
        .split(' ')
        .first;
    final due = _alreadyDue;
    final payDate = DateFormat('MMM d').format(_lastPayday);
    return [
      ..._title(
        firstName.isEmpty ? "You're all set." : "You're all set, $firstName.",
        'Here is where your ${CurrencyFormatter.format(_pay)} goes each month.',
      ),
      SetupCard(
        child: Column(
          children: [
            SplitBar(shares: _shares),
            for (final part in _splitParts)
              _summaryLine(
                part.name,
                '${percentText(part.percent)}%',
                CurrencyFormatter.format(part.amount),
              ),
          ],
        ),
      ),
      if (due.isNotEmpty) ...[
        const SizedBox(height: 12),
        SetupCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Due earlier this month. Which did you already pay?',
                style: setupStrong(context, 14),
              ),
              for (final i in due)
                CheckboxListTile(
                  key: ValueKey('setup-paid-${_bills[i].name}'),
                  contentPadding: EdgeInsets.zero,
                  value: !_stillUnpaid.contains(i),
                  title: Text(
                    '${_bills[i].name} · '
                    '${CurrencyFormatter.format(_bills[i].amount)}',
                    style: setupMuted(context, 14),
                  ),
                  onChanged: (paid) => setState(() {
                    paid == true ? _stillUnpaid.remove(i) : _stillUnpaid.add(i);
                  }),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 12),
      SetupCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Did you get your $payDate $_payWord?',
              style: setupStrong(context, 16),
            ),
            const SizedBox(height: 4),
            Text(
              'It only counts as income once you say yes. You can edit the '
              'amount later.',
              style: setupMuted(context, 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CategoryChoicePill(
                  key: const ValueKey('setup-got-paid'),
                  label: 'Yes, I got paid',
                  isSelected: _gotPaid,
                  onTap: () => setState(() => _gotPaid = true),
                ),
                CategoryChoicePill(
                  key: const ValueKey('setup-not-paid'),
                  label: 'Not yet',
                  isSelected: !_gotPaid,
                  onTap: () => setState(() => _gotPaid = false),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  Widget _summaryLine(String label, String percent, String amount) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Expanded(child: Text(label, style: setupStrong(context, 14))),
        Text(percent, style: setupMuted(context, 13)),
        const SizedBox(width: 12),
        Text(amount, style: setupStrong(context, 14)),
      ],
    ),
  );

  // ── Review changes ───────────────────────────────────────────────

  List<Widget> _reviewPage() {
    final colors = context.kColors;
    final old = _before?.pending ?? _before?.plan;
    final added = [
      for (final b in _bills)
        if (b.templateId == null) b.name,
    ];
    final kept = {for (final b in _bills) b.templateId};
    final removed = [
      for (final b in _savedBills)
        if (!kept.contains(b.templateId)) b.name,
    ];
    final next = nextPaydayOn(_today, _payday);
    final current = _before;

    Widget line(SplitPart part, int index) {
      final was = old?.parts.where((p) => p.key == part.key).firstOrNull;
      final changed = was == null || was.percent != part.percent;
      final note = [
        was == null
            ? '${percentText(part.percent)}% · new'
            : changed
            ? '${percentText(was.percent)}% → ${percentText(part.percent)}%'
            : '${percentText(part.percent)}% · no change',
        if (part.isNeeds && added.isNotEmpty) 'added ${added.join(', ')}',
        if (part.isNeeds && removed.isNotEmpty) 'removed ${removed.join(', ')}',
      ].join(' · ');
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: partColor(context, part.kind, index),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(part.name, style: setupStrong(context, 15)),
                  Text(
                    note,
                    style: setupMuted(
                      context,
                      12,
                    ).copyWith(color: changed ? colors.success : null),
                  ),
                ],
              ),
            ),
            if (was != null && was.amount != part.amount) ...[
              Text(
                CurrencyFormatter.format(was.amount),
                style: setupMuted(
                  context,
                  13,
                ).copyWith(decoration: TextDecoration.lineThrough),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              CurrencyFormatter.format(part.amount),
              style: setupStrong(context, 15),
            ),
          ],
        ),
      );
    }

    // What "right now" does to the money still unspent.
    String nowText = 'This month changes today.';
    if (current != null && current.isPaid && current.plan != null) {
      // The pay already received is split again; a new monthly figure does
      // not change what came in.
      final received = current.payAmount ?? current.plan!.monthlyIncome;
      final before = splitAmounts(received, current.plan!.parts);
      final after = splitAmounts(received, _splitParts);
      final changes = [
        for (final (i, part) in _splitParts.indexed)
          // Bills is left out: a new bill is set aside out of it at once.
          if (current.part(part.key) case final live?
              when !live.isSavings && !live.isNeeds)
            for (final (j, old) in current.plan!.parts.indexed)
              if (old.key == part.key && after[i] != before[j])
                'Your ${part.name} left changes today: '
                    '${CurrencyFormatter.format(live.left)} → '
                    '${CurrencyFormatter.format((CurrencyFormatter.toCentavos(live.left) + CurrencyFormatter.toCentavos(after[i]) - CurrencyFormatter.toCentavos(before[j])) / 100)}',
      ];
      if (changes.isNotEmpty) nowText = '${changes.join('. ')}.';
    }

    Widget option(bool now, String title, String body) {
      final selected = _startNow == now;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            key: ValueKey(now ? 'setup-start-now' : 'setup-start-next'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _startNow = now),
            child: SetupCard(
              borderColor: selected ? colors.textPrimary : null,
              child: Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? colors.textPrimary : colors.textMuted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: setupStrong(context, 15)),
                        Text(body, style: setupMuted(context, 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final parts = _splitParts;
    return [
      ..._title(
        'Check your changes',
        'Here is your new split. Monthly pay '
            '${current?.plan?.monthlyIncome == _pay ? 'stays' : 'is'} '
            '${CurrencyFormatter.format(_pay)}.',
      ),
      SetupCard(
        child: Column(
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0) Divider(height: 1, color: colors.divider),
              line(parts[i], i),
            ],
            Divider(color: colors.divider),
            Row(
              children: [
                Expanded(child: Text('Total', style: setupStrong(context, 14))),
                Text(
                  '✓ 100% · ${CurrencyFormatter.format(_pay)}',
                  style: setupStrong(
                    context,
                    14,
                  ).copyWith(color: colors.success),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Text('WHEN SHOULD THIS START?', style: _overline()),
      const SizedBox(height: 10),
      option(
        false,
        'On my next payday · ${DateFormat('MMM d').format(next)}',
        'This month stays the same. Best if you already spent from your '
            '$_otherNames.',
      ),
      option(true, 'Right now', nowText),
      if (added.isNotEmpty || removed.isNotEmpty)
        Text(
          'Changes to your bills apply right away.',
          style: setupMuted(context, 12),
        ),
    ];
  }

  // ── Intro ────────────────────────────────────────────────────────

  Future<void> _askIsItForYou() async {
    final showTour = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('Is KasyaBa for you?', style: setupDisplay(context, 22)),
        content: Text(
          'KasyaBa is for employees and students who want to know where their '
          'monthly money goes before they spend it. It is not for business '
          'bookkeeping or tracking investments.',
          style: setupMuted(context, 15),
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
      ),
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
          final step = kTourSteps[index];
          final isLast = index == kTourSteps.length - 1;
          return AlertDialog(
            title: Text(step.title, style: setupDisplay(context, 20)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step.body, style: setupMuted(context, 15)),
                const SizedBox(height: 12),
                Text(
                  '${index + 1} of ${kTourSteps.length}',
                  style: setupMuted(context, 12),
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
}

/// Add or change one bill. Pops the bill, or `false` to remove it.
class _BillSheet extends StatefulWidget {
  const _BillSheet({this.bill, required this.suggestions, required this.taken});

  final _Bill? bill;
  final List<String> suggestions;
  final Set<String> taken;

  @override
  State<_BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<_BillSheet> {
  late final _name = TextEditingController(text: widget.bill?.name ?? '');
  late final _amount = TextEditingController(
    text: widget.bill == null
        ? ''
        : NumberFormat('#,##0.##', 'en_US').format(widget.bill!.amount),
  );
  late int? _day = widget.bill?.day;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  double get _value =>
      double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final name = _name.text.trim();
    final duplicate = widget.taken.contains(name.toLowerCase());
    final ready = name.isNotEmpty && !duplicate && _value > 0 && _day != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppSheet(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.bill == null ? 'Add a bill' : 'Change this bill',
              style: setupDisplay(context, 22),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final suggestion in widget.suggestions)
                  CategoryChoicePill(
                    label: suggestion,
                    isSelected: name == suggestion,
                    onTap: () => setState(() => _name.text = suggestion),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('setup-bill-name'),
              controller: _name,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Bill name',
                counterText: '',
                errorText: duplicate ? 'You already added this bill.' : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('setup-bill-amount'),
              controller: _amount,
              keyboardType: kAmountKeyboard,
              inputFormatters: [currencyAmountInputFormatter],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Amount each month',
                prefixText: '₱ ',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: const ValueKey('setup-bill-day'),
              initialValue: _day,
              isExpanded: true,
              menuMaxHeight: 320,
              decoration: const InputDecoration(labelText: 'Due day'),
              items: [
                for (var day = 1; day <= 31; day++)
                  DropdownMenuItem(
                    value: day,
                    child: Text('Every ${ordinalDay(day)}'),
                  ),
              ],
              onChanged: (day) => setState(() => _day = day),
            ),
            const SizedBox(height: 16),
            PillButton(
              label: widget.bill == null ? 'Add bill' : 'Save bill',
              onPressed: ready
                  ? () => Navigator.of(context).pop(
                      _Bill(
                        templateId: widget.bill?.templateId,
                        name: name,
                        amount: _value,
                        day: _day!,
                      ),
                    )
                  : null,
            ),
            if (widget.bill != null)
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  'Remove this bill',
                  style: setupStrong(
                    context,
                    14,
                  ).copyWith(color: colors.danger),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
