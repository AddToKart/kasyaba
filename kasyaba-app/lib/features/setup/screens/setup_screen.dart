import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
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
import '../widgets/setup_widgets.dart';

enum _Page { who, income, split, done, review }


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
}

/// Quick setup after sign-up, and "Edit my setup" from Profile. Nothing is
/// saved until the last page.
///
/// Quick setup only estimates: the monthly amount and its split are a plan. The
/// first time My setup is saved, the amount typed there is the actual salary and
/// replaces the estimate.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.editing = false});

  final bool editing;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late final List<_Page> _pages = widget.editing
      ? const [_Page.income, _Page.split, _Page.review]
      : const [_Page.who, _Page.income, _Page.split, _Page.done];

  /// The first page shown; going back from it leaves the screen.
  static const int _entryIndex = 0;
  late int _index = _entryIndex;
  IncomeType? _incomeType;

  /// "I am not working or studying": shows the page that says the app is not
  /// for them yet.
  bool _notForYou = false;
  final _income = TextEditingController();

  /// Pay arrives on the 30th, or the last day of a shorter month.
  static const int _payday = 30;

  /// The three fixed parts. Their percents are typed and must total 100.
  final List<_Part> _parts = [
    _Part(key: 'needs', name: kNeedsName, kind: kNeeds),
    _Part(key: 'savings', name: 'Savings', kind: kSavings),
    _Part(key: 'wants', name: kWantsName, kind: kWants),
  ];

  bool _loading = false;
  bool _saving = false;

  // What was saved before, when editing.
  SplitSummary? _before;

  /// A student gets "income", not "salary".
  bool get _student =>
      (_incomeType?.name ?? ref.watch(incomeTypeProvider).valueOrNull) ==
      IncomeType.allowance.name;

  /// What the money is called on screen.
  String get _salary => _student ? 'income' : 'salary';

  /// The first real salary is being entered: it replaces the estimate.
  bool get _replacingEstimate => widget.editing && (_before?.isEstimate ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.editing) {
      _loading = true;
      _load();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(needsOnboardingProvider)) _askIsItForYou();
      });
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

  /// A figure filled into a field. It always shows the centavos: 1,500.00.
  static String _plain(double value) =>
      NumberFormat('#,##0.00', 'en_US').format(roundCentavo(value));

  double get _pay =>
      double.tryParse(_income.text.replaceAll(',', '').trim()) ?? 0;

  double get _total => totalPercent(_parts.map((p) => p.value));

  _Part get _savings => _parts.firstWhere((p) => p.kind == kSavings);

  bool get _splitReady => isWholeSplit(_total);

  _Page get _page => _pages[_index];

  bool get _canContinue => switch (_page) {
    _Page.who => _incomeType != null,
    _Page.income => _pay > 0,
    _Page.split => _splitReady,
    _ => true,
  };

  void _goTo(int index) {
    FocusScope.of(context).unfocus();
    setState(() => _index = index);
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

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
    final userId = ref.read(authProvider).userId;
    final onboarding = ref.read(onboardingProvider.notifier);
    if (userId != null) {
      await onboarding.saveAnswers(
        userId: userId,
        incomeType: _incomeType?.name,
        bills: const [],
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
    final actions = ref.read(splitActionsProvider);
    final replacing = _replacingEstimate;
    // The server decides when it starts: now for the first real salary, the
    // next payday once a salary is already in.
    await actions.savePlan(
      monthlyIncome: _pay,
      payday: _payday,
      parts: _splitParts,
    );
    mutator.refreshMoney();
    if (!mounted) return;
    KasyabaToast.showSuccess(
      context,
      replacing
          ? 'Your actual $_salary is saved.'
          : 'Your setup is saved.',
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

    final steps = widget.editing ? 2 : 3;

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
    final blocked = switch (_page) {
      _Page.split when !_canContinue => 'Make the total 100% to continue.',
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
    _Page.who => 'QUESTION 1 OF 3',
    _Page.done => 'ALL DONE',
    _Page.review => null,
    _ => 'STEP ${_index + 1} OF 2',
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
    if (subtitle.isNotEmpty) ...[
      const SizedBox(height: 8),
      Text(subtitle, style: setupMuted(context, 15)),
    ],
    const SizedBox(height: 22),
  ];

  // ── Who ──────────────────────────────────────────────────────────

  List<Widget> _whoPage() => [
    ..._title('Pick the one that fits you.', ''),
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

  List<Widget> _incomePage() {
    final colors = context.kColors;
    final replacing = _replacingEstimate;
    return [
      ..._title(
        replacing
            ? 'What $_salary did you actually receive?'
            : widget.editing
            ? 'What is your monthly income?'
            : 'What is your estimated monthly income?',
        replacing
            ? 'Enter the actual ${_student ? 'income' : 'salary or income'} '
                  'you received. It replaces your estimate.'
            : widget.editing
            ? 'Used to plan your split. It does not change money you already '
                  'recorded.'
            : 'Enter your estimated total income for one month.',
      ),
      TextField(
        key: const ValueKey('setup-monthly-pay'),
        controller: _income,
        inputFormatters: [groupedAmountInputFormatter],
        keyboardType: kAmountKeyboard,
        onChanged: (_) => setState(() {}),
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
              : 'This is only an estimate. You can replace it with your real '
                    '$_salary later.',
          textAlign: TextAlign.center,
          style: setupMuted(context, 14),
        ),
      ),
    ];
  }

  // ── Split ────────────────────────────────────────────────────────

  List<(Color, double)> get _shares => [
    for (var i = 0; i < _parts.length; i++)
      (partColor(context, _parts[i].kind, i), _parts[i].value),
  ];

  String get _splitIntro => _replacingEstimate
      ? 'Split your actual $_salary between the three parts. The total must be '
            '100%.'
      : 'Choose how much of your ${_student ? 'income' : 'pay'} goes to each '
            'part. The total must be 100%.';

  List<Widget> _splitPage() {
    return [
      ..._title(
        _student ? 'Split your income' : 'Split your pay',
        _splitIntro,
      ),
      SplitBar(shares: _shares),
      const SizedBox(height: 14),
      SetupCard(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        child: Column(
          children: [
            for (var i = 0; i < _parts.length; i++) ...[
              if (i > 0) Divider(height: 1, color: context.kColors.divider),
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

  /// A part's name and what it is for.
  Widget _partName(_Part part) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        part.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: setupStrong(context, 15),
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
        'The money set aside for your recurring bills, such as rent and '
            'electricity. Bills only remind you of due dates. When you mark one '
            'as paid, you say how much and which part it came from.',
      kSavings => 'The money you set aside. Your goals are paid from it.',
      _ =>
        'The money you are free to spend, such as on food, fare and wants.',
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
                ? ' Lower a part by $gap so it adds up to 100%.'
                : ' Add $gap to a part so it adds up to 100%.'}',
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
    return [
      ..._title(
        firstName.isEmpty ? "You're all set." : "You're all set, $firstName.",
        'Here is how your estimated ${CurrencyFormatter.format(_pay)} is '
            'split. It is only a plan until you receive your real $_salary.',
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
    final next = nextPaydayOn(_today, _payday);
    final estimate = _before?.estimateAmount;

    Widget line(SplitPart part, int index) {
      final was = old?.parts.where((p) => p.key == part.key).firstOrNull;
      final changed = was == null || was.percent != part.percent;
      final note = was == null
          ? '${percentShown(part.percent)}% · new'
          : changed
          ? '${percentShown(was.percent)}% → ${percentShown(part.percent)}%'
          : '${percentShown(part.percent)}% · no change';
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

    final parts = _splitParts;
    return [
      ..._title(
        estimate != null ? 'Check your actual $_salary' : 'Check your changes',
        'Here is your new split of ${CurrencyFormatter.format(_pay)}.',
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
      SetupCard(
        key: const ValueKey('setup-review-note'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: colors.textPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                estimate != null
                    ? 'Your estimate of ${CurrencyFormatter.format(estimate)} '
                          'is replaced by this actual $_salary. It shows in '
                          'Activity as income and Home updates now. You only '
                          'do this once: add every later $_salary in Activity.'
                    : 'Money you already recorded does not change. A new '
                          'split starts on your next payday, '
                          '${DateFormat('MMM d').format(next)}. Add new '
                          'income in Activity.',
                style: setupMuted(context, 13),
              ),
            ),
          ],
        ),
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
