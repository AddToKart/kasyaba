import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/split_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../tour/tour.dart';
import '../../transactions/widgets/category_picker_sheet.dart'
    show CategoryChoicePill;
import '../widgets/setup_widgets.dart';

enum _Page { who, income, bills, split, done, review }

/// One row of the bills page, typed into directly.
class _Bill {
  _Bill({this.templateId, String name = '', String amount = '', this.day = 1})
    : nameText = TextEditingController(text: name),
      amountText = TextEditingController(text: amount);

  /// Set for a bill already saved.
  final String? templateId;
  final TextEditingController nameText;
  final TextEditingController amountText;
  int day;

  String get name => nameText.text.trim();

  double get amount =>
      double.tryParse(amountText.text.replaceAll(',', '').trim()) ?? 0;

  /// A row nothing was typed in. A saved bill emptied out is not one: it has
  /// to be filled in again or removed.
  bool get isBlank => templateId == null && name.isEmpty && amount == 0;

  void dispose() {
    nameText.dispose();
    amountText.dispose();
  }
}

/// A saved bill as it was when setup opened.
typedef _Saved = ({String? templateId, String name, double amount, int day});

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
  const SetupScreen({
    super.key,
    this.editing = false,
    this.startOnBills = false,
  });

  final bool editing;

  /// Opens My setup on the bills page, such as from Plan's "Add a bill".
  /// Going back from there leaves My setup.
  final bool startOnBills;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late final List<_Page> _pages = widget.editing
      ? const [_Page.income, _Page.bills, _Page.split, _Page.review]
      : const [_Page.who, _Page.income, _Page.bills, _Page.split, _Page.done];

  /// The first page shown; going back from it leaves the screen.
  late final int _entryIndex = widget.editing && widget.startOnBills ? 1 : 0;
  late int _index = _entryIndex;
  IncomeType? _incomeType;

  /// "I am not working or studying": shows the page that says the app is not
  /// for them yet.
  bool _notForYou = false;
  final _income = TextEditingController();

  /// Pay arrives on the 30th, or the last day of a shorter month.
  static const int _payday = 30;
  final List<_Bill> _bills = [];

  /// The row just added, so the keyboard opens on it.
  _Bill? _focusBill;
  final List<_Part> _parts = [
    _Part(key: 'needs', name: kNeedsName, kind: kNeeds),
    _Part(key: 'savings', name: 'Savings', kind: kSavings),
    _Part(key: 'wants', name: kWantsName, kind: kWants),
  ];

  /// Bills already due this month that were not paid yet.
  final Set<_Bill> _stillUnpaid = {};

  /// Null until the person answers; the last step needs an answer.
  bool? _gotPaid;
  bool _startNow = true;
  bool _payTyped = false;
  bool _loading = false;
  bool _saving = false;

  // What was saved before, when editing.
  SplitSummary? _before;
  List<_Saved> _savedBills = const [];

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
      if (mounted) {
        setState(() {
          _readBills(templates);
          _savedBills = _snapshot();
        });
      }
    } catch (_) {
      // They can still be added by hand.
    }
  }

  static double _aMonth(double amount, int timesAYear) =>
      (CurrencyFormatter.toCentavos(amount) * timesAYear + 11) ~/ 12 / 100;

  List<_Saved> _snapshot() => [
    for (final b in _bills)
      (templateId: b.templateId, name: b.name, amount: b.amount, day: b.day),
  ];

  void _readBills(List<Map<String, dynamic>> templates) {
    for (final bill in _bills) {
      bill.dispose();
    }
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
              amount: _plain(amount),
              day: (t['dayOfMonth'] as num?)?.toInt() ?? starts?.day ?? 1,
            ),
          );
        // A year of them over twelve months, rounded up to the centavo.
        case 'weekly':
          _otherBills = roundCentavo(_otherBills + _aMonth(amount, 52));
        case 'biweekly':
          _otherBills = roundCentavo(_otherBills + _aMonth(amount, 26));
      }
    }
  }

  @override
  void dispose() {
    _income.dispose();
    for (final bill in _bills) {
      bill.dispose();
    }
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
          for (final part in _parts) {
            part.percent.dispose();
          }
          _parts
            ..clear()
            ..addAll([
              for (final p in plan.parts)
                _Part(
                  key: p.key,
                  name: p.name,
                  kind: p.kind,
                  percent: percentText(p.percent),
                  categoryIds: p.categoryIds,
                  note: p.note,
                ),
            ]);
        }
        _readBills(templates);
        _savedBills = _snapshot();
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

  /// A figure filled into a field. It always shows the centavos: 1,500.00.
  static String _plain(double value) =>
      NumberFormat('#,##0.00', 'en_US').format(roundCentavo(value));

  double get _pay =>
      double.tryParse(_income.text.replaceAll(',', '').trim()) ?? 0;

  /// The rows that are bills: blank ones are left out.
  List<_Bill> get _listed => [
    for (final b in _bills)
      if (!b.isBlank) b,
  ];

  /// Every bill added up in whole centavos. Adding pesos as decimals drifts
  /// (twelve ₱19.99 bills come to 239.88000000000002), which made a list that
  /// matched the pay exactly look like it was over it.
  double get _billsTotal =>
      _bills.fold<int>(
        CurrencyFormatter.toCentavos(_otherBills),
        (sum, b) => sum + CurrencyFormatter.toCentavos(b.amount),
      ) /
      100;

  /// What is still wrong with the bill rows, in words.
  String? get _billsProblem {
    final seen = <String>{};
    for (final bill in _listed) {
      if (bill.name.isEmpty || bill.amount <= 0) {
        return 'Give each bill a name and an amount.';
      }
      if (!seen.add(bill.name.toLowerCase())) {
        return 'Two bills have the same name.';
      }
    }
    return null;
  }

  double get _needsMinimum => percentNeeded(_pay, _billsTotal);

  double get _total => totalPercent(_parts.map((p) => p.value));

  _Part get _needs => _parts.firstWhere((p) => p.kind == kNeeds);
  _Part get _savings => _parts.firstWhere((p) => p.kind == kSavings);

  /// The bills take the whole pay, so there is nothing left to split. Savings
  /// may stay at 0% then; setup can still be finished.
  bool get _nothingToSplit => _pay > 0 && _needs.value >= 100;

  bool get _splitReady => isWholeSplit(_total);

  _Page get _page => _pages[_index];

  bool get _canContinue => switch (_page) {
    _Page.who => _incomeType != null,
    _Page.income => _pay > 0,
    _Page.bills => _billsTotal <= _pay && _billsProblem == null,
    _Page.split => _splitReady,
    _ => true,
  };

  void _goTo(int index) {
    FocusScope.of(context).unfocus();
    setState(() {
      // Coming back to the bills must not reopen the keyboard.
      _focusBill = null;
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

  List<_Bill> get _alreadyDue => [
    for (final bill in _listed)
      if (_dueThisPeriod(bill).isBefore(_today)) bill,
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

    // Bills an older account already had are updated, not added again.
    await _updateSavedBills();
    // Names already saved are skipped, so trying again adds nothing twice.
    final saved = {
      for (final t in await _templates()) t['name'].toString().toLowerCase(),
    };
    for (final bill in _listed) {
      if (bill.templateId != null) continue;
      if (saved.contains(bill.name.toLowerCase())) continue;
      await mutator.addBill(
        name: bill.name,
        amount: bill.amount,
        startsOn: _dueThisPeriod(bill),
      );
    }
    final paid = [
      for (final bill in _alreadyDue)
        if (!_stillUnpaid.contains(bill)) bill,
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
    if (_gotPaid == true) await actions.confirmPay(amount: _pay);

    final userId = ref.read(authProvider).userId;
    final onboarding = ref.read(onboardingProvider.notifier);
    if (userId != null) {
      await onboarding.saveAnswers(
        userId: userId,
        incomeType: _incomeType?.name,
        bills: [for (final bill in _listed) bill.name],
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

  /// Removes the saved bills that were taken off the list and sends the ones
  /// that changed.
  Future<void> _updateSavedBills() async {
    final dio = ref.read(dioProvider);
    final kept = {for (final b in _listed) b.templateId};
    for (final old in _savedBills) {
      if (!kept.contains(old.templateId)) {
        await dio.post('/bill-templates/${old.templateId}/archive');
      }
    }
    for (final bill in _listed) {
      if (bill.templateId == null) continue;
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
  }

  /// This month's pay is already in and the monthly pay was edited, so what
  /// Home shows has to follow it.
  bool get _repay {
    final current = _before;
    final plan = current?.plan;
    if (current == null || plan == null || !current.isPaid) return false;
    return current.payAmount != _pay &&
        (_payTyped || _pay != plan.monthlyIncome);
  }

  Future<void> _saveChanges() => _run(() async {
    final mutator = ref.read(transactionMutatorProvider);
    final actions = ref.read(splitActionsProvider);
    await actions.savePlan(
      monthlyIncome: _pay,
      payday: _payday,
      parts: _splitParts,
      startNow: _startNow,
    );
    if (_startNow && _repay) await actions.confirmPay(amount: _pay);
    await _updateSavedBills();
    for (final bill in _listed) {
      if (bill.templateId != null) continue;
      await mutator.addBill(
        name: bill.name,
        amount: bill.amount,
        startsOn: nextDayOfMonth(_today, bill.day),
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

    if (_notForYou) return _notForYouPage();

    final steps = widget.editing ? 3 : 4;

    return PopScope(
      canPop: _index == _entryIndex,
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
                    label: _headerLabel(steps),
                    page: _index >= steps ? steps - 1 : _index,
                    pages: _page == _Page.review ? 0 : steps,
                    onBack: _saving
                        ? null
                        : _index > _entryIndex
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
        // Whether the pay is in decides how the money starts, so it is asked.
        action = _gotPaid == null ? null : _finish;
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
    final blocked = switch (_page) {
      _Page.split when !_canContinue => 'Make the total 100% to continue.',
      _Page.bills => _billsProblem,
      _Page.done when _gotPaid == null =>
        'Choose "Yes, I got paid" or "Not yet" to open your dashboard.',
      _ => null,
    };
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
        blocked ?? 'Calculated on your device. Your numbers stay yours.',
        textAlign: TextAlign.center,
        style: setupMuted(
          context,
          12,
        ).copyWith(color: blocked != null ? colors.danger : null),
      ),
    ];
  }

  /// The top-right label: "QUESTION 2 OF 4" while answering.
  String _headerLabel(int steps) {
    if (widget.editing) return 'EDIT MY SETUP';
    return switch (_page) {
      _Page.done => 'ALL DONE',
      _Page.review => 'QUICK SETUP',
      _ => 'QUESTION ${_index + 1} OF $steps',
    };
  }

  /// Only the edit flow repeats the step above the title; setup shows it in the
  /// header.
  String? get _step => switch (_page) {
    _ when !widget.editing => null,
    _Page.who => 'QUESTION 1 OF 4',
    _Page.done => 'ALL DONE',
    _Page.review => null,
    _ => 'STEP ${_index + 1} OF 3',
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
    const SizedBox(height: 6),
    Center(
      child: TextButton(
        key: const ValueKey('setup-not-working-or-studying'),
        onPressed: () => setState(() => _notForYou = true),
        child: Text(
          'I am not working or studying',
          style: setupStrong(context, 15),
        ),
      ),
    ),
  ];

  /// Signs out someone the app cannot work for.
  Future<void> _leaveToLogin() async {
    setState(() => _saving = true);
    await ref.read(authProvider.notifier).logout();
    if (mounted) setState(() => _saving = false);
  }

  /// "Sorry, this app is not for you yet", for someone who is neither working
  /// nor studying.
  Widget _notForYouPage() {
    final colors = context.kColors;
    void back() => setState(() => _notForYou = false);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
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
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton.outlined(
                      tooltip: 'Back',
                      onPressed: _saving ? null : back,
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.textPrimary,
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
                          style: setupDisplay(context, 28),
                        ),
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            style: setupMuted(context, 15),
                            children: [
                              const TextSpan(text: 'KasyaBa? is made for '),
                              TextSpan(
                                text: 'employees',
                                style: setupStrong(context, 15),
                              ),
                              const TextSpan(text: ' and '),
                              TextSpan(
                                text: 'students',
                                style: setupStrong(context, 15),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        SetupCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Why?', style: setupStrong(context, 16)),
                              const SizedBox(height: 8),
                              Text(
                                'The app plans your spending around your next '
                                'salary or allowance. Without a regular salary '
                                'or allowance, the numbers would not be right '
                                'for you.',
                                style: setupMuted(context, 15),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SetupCard(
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
                                  style: setupMuted(context, 14),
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
                    isLoading: _saving,
                    onPressed: _saving ? null : _leaveToLogin,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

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
        'What is your estimated monthly income?',
        'Enter your estimated total income for one month.',
      ),
      TextField(
        key: const ValueKey('setup-monthly-pay'),
        controller: _income,
        inputFormatters: [groupedAmountInputFormatter],
        keyboardType: kAmountKeyboard,
        onChanged: (_) => setState(() => _payTyped = true),
        style: setupDisplay(context, 34),
        decoration: InputDecoration(
          prefixText: '\u20b1 ',
          prefixStyle: setupDisplay(context, 34),
          hintText: '0',
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 20,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(40),
            borderSide: BorderSide(color: colors.textPrimary, width: 1.5),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(40),
            borderSide: BorderSide(color: colors.textPrimary, width: 2),
          ),
        ),
      ),
      const SizedBox(height: 14),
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
                child: Text(
                  'Paid daily, weekly, or twice a month? Add it all up for '
                  'the month.',
                  style: setupStrong(context, 14),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.textMuted),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      Center(
        child: Text(
          widget.editing
              ? 'No change? Just tap Continue.'
              : 'You can update this anytime.',
          style: setupMuted(context, 14),
        ),
      ),
    ];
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
        'List your bills first. Edit them anytime.',
      ),
      SetupCard(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        child: Column(
          children: [
            for (var i = 0; i < _bills.length; i++) ...[
              _billRow(i),
              Divider(height: 1, color: colors.divider),
            ],
            TextButton.icon(
              key: const ValueKey('setup-add-bill'),
              onPressed: () => setState(() {
                final bill = _Bill();
                _bills.add(bill);
                _focusBill = bill;
              }),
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
                  child: Row(
                    children: [
                      Flexible(
                        child: Text('Total', style: setupMuted(context, 14)),
                      ),
                      if (_pay > 0)
                        FormulaExamples.billsTotal(
                          [
                            for (final b in _listed) b.amount,
                            if (_otherBills > 0) _otherBills,
                          ],
                          total,
                          _pay,
                          _needsMinimum,
                        ),
                    ],
                  ),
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
                      style: setupDisplay(context, 24),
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
                  : 'That is ${percentShown(_needsMinimum)}% of your '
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
      // Only while nothing is listed, so it can never drop a typed bill.
      if (_listed.isEmpty && _otherBills == 0) ...[
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            key: const ValueKey('setup-no-bills'),
            onPressed: () => _goTo(_index + 1),
            child: Text(
              "I don't have monthly bills",
              style: setupStrong(context, 15),
            ),
          ),
        ),
      ],
    ];
  }

  /// Icon, name over due day, and the amount, all changed in place.
  Widget _billRow(int index) {
    final colors = context.kColors;
    final bill = _bills[index];
    UnderlineInputBorder line(Color color) =>
        UnderlineInputBorder(borderSide: BorderSide(color: color));
    return Padding(
      key: ObjectKey(bill),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.cardBorder),
            ),
            child: Icon(_billIcon(bill.name), size: 20, color: colors.icon),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: ValueKey('setup-bill-name-$index'),
                  controller: bill.nameText,
                  autofocus: bill == _focusBill,
                  maxLength: 200,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  style: setupStrong(context, 15),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    counterText: '',
                    hintText: 'Type a name',
                    hintStyle: setupMuted(context, 15),
                    contentPadding: const EdgeInsets.symmetric(vertical: 3),
                    border: InputBorder.none,
                    // The line shows where to type until there is a name.
                    enabledBorder: bill.name.isEmpty
                        ? line(colors.cardBorder)
                        : InputBorder.none,
                    focusedBorder: line(colors.textPrimary),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Change due date, every ${ordinalDay(bill.day)}',
                  excludeSemantics: true,
                  child: InkWell(
                    key: ValueKey('setup-bill-day-$index'),
                    onTap: () => _editDueDay(bill),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Every ${ordinalDay(bill.day)}',
                              style: setupMuted(context, 12),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_calendar_outlined,
                            size: 14,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            // Grows with the figure so the centavos are never cut off.
            width: (50 + bill.amountText.text.length * 8.6).clamp(112.0, 176.0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.cardBorder),
            ),
            child: Row(
              children: [
                Text('₱', style: setupMuted(context, 14)),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    key: ValueKey('setup-bill-amount-$index'),
                    controller: bill.amountText,
                    textAlign: TextAlign.right,
                    keyboardType: kAmountKeyboard,
                    inputFormatters: [groupedAmountInputFormatter],
                    onChanged: (_) => setState(() {}),
                    style: setupStrong(context, 15),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      filled: false,
                      hintText: '0',
                      hintStyle: setupMuted(context, 15),
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Remove this bill',
            excludeSemantics: true,
            child: InkResponse(
              key: ValueKey('setup-bill-delete-$index'),
              radius: 20,
              onTap: () => _removeBill(bill),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                child: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Picks the day a bill falls due. It can also be removed from here.
  Future<void> _editDueDay(_Bill bill) async {
    FocusScope.of(context).unfocus();
    // A day number, or 0 to remove the bill.
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;
        return AppSheet(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                bill.name.isEmpty
                    ? 'When is it due?'
                    : 'When is ${bill.name} due?',
                style: setupDisplay(sheetContext, 22),
              ),
              const SizedBox(height: 4),
              Text(
                'Every month on this day.',
                style: setupMuted(sheetContext, 13),
              ),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                children: [
                  for (var day = 1; day <= 31; day++)
                    InkResponse(
                      key: ValueKey('due-day-$day'),
                      onTap: () => Navigator.of(sheetContext).pop(day),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: day == bill.day ? colors.primaryButton : null,
                        ),
                        child: Text(
                          '$day',
                          style: setupStrong(sheetContext, 14).copyWith(
                            color: day == bill.day
                                ? colors.onPrimaryButton
                                : null,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('setup-bill-remove'),
                onPressed: () => Navigator.of(sheetContext).pop(0),
                child: Text(
                  'Remove this bill',
                  style: setupStrong(
                    sheetContext,
                    14,
                  ).copyWith(color: colors.danger),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    if (result == 0) {
      _removeBill(bill);
      return;
    }
    setState(() {
      bill.day = result;
      _stillUnpaid.clear();
    });
  }

  /// Takes a bill off the list.
  void _removeBill(_Bill bill) {
    FocusScope.of(context).unfocus();
    setState(() {
      _bills.remove(bill);
      // Disposed after the row has let go of its fields.
      WidgetsBinding.instance.addPostFrameCallback((_) => bill.dispose());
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
    final share = '${percentShown(_needs.value)}%';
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
    if (_billsTotal == 0) {
      return 'You have no monthly bills. Split your pay between '
          '${_savings.name} and $_otherNames so the total is 100%.';
    }
    return 'Your $bills take $share. Split the rest between ${_savings.name} '
        'and $_otherNames so the total is 100%.';
  }

  /// The parts besides Bills and Savings, as the sentences name them.
  String get _otherNames =>
      _parts.where((p) => p.kind == kWants).firstOrNull?.name ??
      'your other parts';

  List<Widget> _splitPage() {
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
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('setup-add-part'),
          onPressed: _parts.length >= 8 ? null : _addPart,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a part'),
        ),
      ),
      _splitStatus(),
      if (_nothingToSplit) ...[
        const SizedBox(height: 10),
        SetupCard(
          key: const ValueKey('setup-nothing-to-split'),
          borderColor: context.kColors.warning,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: context.kColors.warning),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your bills use all of your pay, so nothing is left to '
                  'split. You can finish setup now. Lower a bill or raise '
                  'your pay later to start saving.',
                  style: setupMuted(context, 13),
                ),
              ),
            ],
          ),
        ),
      ],
      if (_savings.value <= 0 &&
          _savings.percent.text.isNotEmpty &&
          !_nothingToSplit) ...[
        const SizedBox(height: 8),
        Text(
          'Savings is 0%. You can still put money in it, or in a goal, from '
          'Personal spending any time.',
          key: const ValueKey('setup-savings-zero'),
          style: setupMuted(context, 13),
        ),
      ],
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

  /// A part's name and what it is for.
  Widget _partName(_Part part, {bool locked = false}) => Column(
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
      InkResponse(
        key: ValueKey('setup-meaning-${part.key}'),
        onTap: () => _showMeaning(part),
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2, right: 8),
          child: Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: context.kColors.textSecondary,
            semanticLabel: 'What is ${part.name}?',
          ),
        ),
      ),
    ],
  );

  /// What a part is for, in a sentence.
  Future<void> _showMeaning(_Part part) {
    FocusScope.of(context).unfocus();
    final meaning = switch (part.kind) {
      kNeeds =>
        'The money set aside for your recurring bills. It is worked out from '
            'your bill list, so its percent cannot be typed.',
      kSavings => 'The money you set aside. Your goals are paid from it.',
      kWants =>
        'The money you are free to spend, such as on food, fare and wants.',
      _ =>
        'A part you added. An expense comes out of it when you choose it '
            'under From.',
    };
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => AppSheet(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(part.name, style: setupDisplay(sheetContext, 22)),
            const SizedBox(height: 8),
            Text(meaning, style: setupMuted(sheetContext, 14)),
            const SizedBox(height: 18),
            PillButton(
              label: 'Got it',
              onPressed: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addPart() async {
    var typed = '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.kColors.card,
        title: const Text('Name the new part'),
        content: TextField(
          key: const ValueKey('setup-part-name'),
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (value) => typed = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(typed),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() {
      _parts.add(
        _Part(
          key: 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
          name: name.trim(),
          kind: kCustom,
        ),
      );
    });
  }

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
            '${percentShown(_needs.value)}%',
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
    final over = percentOver(_total) > 0;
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

  /// The "?" behind each part's peso amount.
  Widget _splitHelp() => FormulaExamples.splitShare(_pay, [
    for (final part in _splitParts)
      (name: part.name, percent: part.percent, amount: part.amount),
  ]);

  /// ALL SET, OVER BY or what is still to be placed.
  Widget _splitStatus() {
    final colors = context.kColors;
    final total = _total;
    final over = percentOver(total) > 0;
    final done = isWholeSplit(total);
    final allotted = _splitParts.fold<double>(0, (sum, p) => sum + p.amount);
    final tone = over
        ? colors.danger
        : done
        ? colors.success
        : colors.textPrimary;
    // Rounded the way that cannot overshoot: what is left rounds down, what is
    // over rounds up.
    final gap =
        '${percentText(over ? percentOver(total) : percentToPlace(total))}%';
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
              _splitHelp(),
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
            Align(alignment: Alignment.centerRight, child: _splitHelp()),
            SplitBar(shares: _shares),
            for (final part in _splitParts)
              _summaryLine(
                part.name,
                '${percentShown(part.percent)}%',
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
              for (final bill in due)
                CheckboxListTile(
                  key: ValueKey('setup-paid-${bill.name}'),
                  contentPadding: EdgeInsets.zero,
                  value: !_stillUnpaid.contains(bill),
                  title: Text(
                    '${bill.name} · ${CurrencyFormatter.format(bill.amount)}',
                    style: setupMuted(context, 14),
                  ),
                  onChanged: (paid) => setState(() {
                    paid == true
                        ? _stillUnpaid.remove(bill)
                        : _stillUnpaid.add(bill);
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
                  isSelected: _gotPaid == true,
                  onTap: () => setState(() => _gotPaid = true),
                ),
                CategoryChoicePill(
                  key: const ValueKey('setup-not-paid'),
                  label: 'Not yet',
                  isSelected: _gotPaid == false,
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
      for (final b in _listed)
        if (b.templateId == null) b.name,
    ];
    final kept = {for (final b in _listed) b.templateId};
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
            ? '${percentShown(part.percent)}% · new'
            : changed
            ? '${percentShown(was.percent)}% → ${percentShown(part.percent)}%'
            : '${percentShown(part.percent)}% · no change',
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
      final had = current.payAmount ?? current.plan!.monthlyIncome;
      final received = _repay ? _pay : had;
      final before = splitAmounts(had, current.plan!.parts);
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
      final lines = [
        if (_repay)
          'This month’s pay becomes ${CurrencyFormatter.format(_pay)}',
        ...changes,
      ];
      if (lines.isNotEmpty) nowText = '${lines.join('. ')}.';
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
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text('Total', style: setupStrong(context, 14)),
                      ),
                      _splitHelp(),
                    ],
                  ),
                ),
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
      option(true, 'Right now', nowText),
      option(
        false,
        'On my next payday · ${DateFormat('MMM d').format(next)}',
        'This month stays the same. Best if you already spent from your '
            '$_otherNames.',
      ),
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
      barrierDismissible: false,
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
              if (index > 0)
                TextButton(
                  onPressed: () => setDialogState(() => index -= 1),
                  child: const Text('Back'),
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
