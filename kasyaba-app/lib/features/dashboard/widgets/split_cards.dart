import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart'
    show billsProvider, userProfileProvider;
import '../../../core/providers/onboarding_provider.dart'
    show incomeTypeProvider;
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/split_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/formula_help.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../setup/widgets/setup_widgets.dart';
import '../../transactions/widgets/category_picker_sheet.dart'
    show CategoryChoicePill;
import 'move_money_sheet.dart';

String _money(double value) => CurrencyFormatter.format(value);

/// "₱100,000" without the centavos when there are none.
String _short(double value) => CurrencyFormatter.format(
  value,
  decimalDigits: CurrencyFormatter.toCentavos(value) % 100 == 0 ? 0 : 2,
);

String _day(DateTime date) => DateFormat('MMM d').format(date);

/// Runs a change and says why if it could not be saved.
Future<void> _attempt(
  BuildContext context,
  Future<void> Function() change, {
  String? done,
}) async {
  try {
    await change();
    if (done != null && context.mounted) {
      KasyabaToast.showSuccess(context, done);
    }
  } catch (e) {
    if (context.mounted) {
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not save. Try again.'),
      );
    }
  }
}

/// Asks for an amount; null when cancelled.
Future<double?> askAmount(
  BuildContext context, {
  required String title,
  double? initial,
}) {
  final controller = TextEditingController(
    text: initial == null ? '' : NumberFormat('0.##').format(initial),
  );
  return showDialog<double>(
    context: context,
    builder: (dialogContext) {
      void submit() {
        final value = double.tryParse(
          controller.text.replaceAll(',', '').trim(),
        );
        if (value != null && value > 0) {
          Navigator.of(dialogContext).pop(value);
        }
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey('amount-dialog-field'),
          controller: controller,
          autofocus: true,
          keyboardType: kAmountKeyboard,
          inputFormatters: [currencyAmountInputFormatter],
          decoration: const InputDecoration(prefixText: '₱ '),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: submit, child: const Text('Save')),
        ],
      );
    },
  );
}

/// "Did you get paid?" Nothing counts as income until the user says yes.
class PaydayCard extends ConsumerStatefulWidget {
  const PaydayCard({super.key, required this.summary});

  final SplitSummary summary;

  @override
  ConsumerState<PaydayCard> createState() => _PaydayCardState();
}

class _PaydayCardState extends ConsumerState<PaydayCard> {
  double? _amount;

  /// Where last month's leftover is gathered; null leaves it where it is.
  String? _leftoverTo;
  bool _saving = false;

  /// "Yes" was tapped and Savings is owed money. The pay is saved once the user
  /// also says whether to give that back.
  bool _paid = false;

  Future<void> _confirm({required bool payBack}) async {
    setState(() => _saving = true);
    final amount = _amount ?? widget.summary.plan!.monthlyIncome;
    await _attempt(
      context,
      () => ref
          .read(splitActionsProvider)
          .confirmPay(
            amount: amount,
            payBack: payBack,
            leftoverTo: _leftoverTo,
          ),
      done: '${_short(amount)} added and split.',
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final summary = widget.summary;
    final plan = summary.plan!;
    final amount = _amount ?? plan.monthlyIncome;
    final isToday = summary.periodStart == summary.today;
    // Started in the middle of a pay period, and no pay was ever confirmed: the
    // pay is mostly spent already, so ask what is left instead.
    final opening = summary.firstPay && !isToday;
    final owed = summary.owedToSavings;
    final incomeType =
        ref.watch(userProfileProvider).valueOrNull?.incomeType ??
        ref.watch(incomeTypeProvider).valueOrNull;
    final payWord = switch (incomeType) {
      'salary' => 'salary',
      'allowance' => 'allowance',
      _ => 'pay',
    };

    final payday = SetupCard(
      key: const ValueKey('payday-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_day(summary.periodStart).toUpperCase()} · PAYDAY',
            style: setupMuted(
              context,
              12,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            opening
                ? 'How much do you have now?'
                : isToday
                ? 'Did you get paid today?'
                : 'Did you get paid?',
            style: setupDisplay(context, 22),
          ),
          if (opening) ...[
            const SizedBox(height: 4),
            Text(
              'You started in the middle of this pay period. Enter what is '
              'left of your $payWord, and the app will split it.',
              key: const ValueKey('payday-opening-note'),
              style: setupMuted(context, 13),
            ),
          ],
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(
                  text: opening ? 'You have now: ' : 'Your $payWord: ',
                  style: setupMuted(context, 14),
                  children: [
                    TextSpan(
                      text: '+${_short(amount)}',
                      style: setupStrong(
                        context,
                        14,
                      ).copyWith(color: colors.success),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey('payday-change-amount'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  minimumSize: const Size(0, 32),
                ),
                onPressed: () async {
                  final value = await askAmount(
                    context,
                    title: opening
                        ? 'How much do you have now?'
                        : 'How much did you get?',
                    initial: amount,
                  );
                  if (value != null && mounted) {
                    setState(() => _amount = value);
                  }
                },
                child: Text(opening ? 'Change amount' : 'Different amount'),
              ),
            ],
          ),
          _preview(amount),
          if (summary.leftover > 0) ...[
            const SizedBox(height: 6),
            Text(
              'You still have ${_money(summary.leftover)} from before. Where '
              'should it go?',
              style: setupMuted(context, 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CategoryChoicePill(
                  key: const ValueKey('leftover-keep'),
                  label: 'Keep it where it is',
                  isSelected: _leftoverTo == null,
                  onTap: () => setState(() => _leftoverTo = null),
                ),
                for (final part in summary.parts)
                  CategoryChoicePill(
                    key: ValueKey(
                      part.isSavings ? 'leftover-save' : 'leftover-${part.key}',
                    ),
                    label: 'Move to ${part.name}',
                    isSelected: _leftoverTo == part.key,
                    onTap: () => setState(() => _leftoverTo = part.key),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (owed > 0 && _paid)
            InkWell(
              key: const ValueKey('payday-paid'),
              onTap: _saving ? null : () => setState(() => _paid = false),
              child: Row(
                children: [
                  Icon(Icons.check_rounded, size: 18, color: colors.success),
                  const SizedBox(width: 8),
                  Text(
                    'Yes, I got paid',
                    style: setupStrong(
                      context,
                      14,
                    ).copyWith(color: colors.success),
                  ),
                ],
              ),
            )
          else ...[
            PillButton(
              label: opening ? 'Split this amount' : 'Yes, I got paid',
              isLoading: _saving,
              onPressed: _saving
                  ? null
                  : owed > 0
                  ? () => setState(() => _paid = true)
                  : () => _confirm(payBack: true),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const ValueKey('payday-not-yet'),
              onPressed: _saving
                  ? null
                  : () => ref.read(payPutOffProvider.notifier).state =
                        summary.periodStart,
              child: const Text('Not yet'),
            ),
          ],
        ],
      ),
    );

    if (owed <= 0 || !_paid) return payday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        payday,
        const SizedBox(height: 14),
        _payBackCard(amount, owed),
      ],
    );
  }

  /// How [amount] would be split, before anything is saved.
  Widget _preview(double amount) {
    final colors = context.kColors;
    final plan = widget.summary.plan!;
    final planned = plan.monthlyIncome;
    final shares = splitAmounts(amount, plan.parts, plannedPay: planned);
    final differs =
        CurrencyFormatter.toCentavos(amount) !=
        CurrencyFormatter.toCentavos(planned);
    final needs = plan.parts.where((p) => p.isNeeds).firstOrNull;
    final plannedBills = needs == null
        ? 0.0
        : shareOf(planned, needs.percent);
    final short = differs && needs != null && amount < plannedBills;
    final rows = [
      for (final (i, p) in plan.parts.indexed)
        (name: p.name, kind: p.kind, percent: p.percent, amount: shares[i]),
    ];

    return Column(
      key: const ValueKey('payday-preview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                'IT WILL BE SPLIT',
                style: setupMuted(
                  context,
                  11,
                ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
              ),
            ),
            differs
                ? FormulaExamples.splitOtherPay(
                    pay: amount,
                    plannedPay: planned,
                    parts: rows,
                  )
                : FormulaExamples.splitShare(amount, [
                    for (final r in rows)
                      (name: r.name, percent: r.percent, amount: r.amount),
                  ]),
          ],
        ),
        for (final (i, p) in plan.parts.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(child: Text(p.name, style: setupMuted(context, 14))),
                Text(
                  _money(shares[i]),
                  key: ValueKey('payday-preview-${p.key}'),
                  style: setupStrong(context, 14),
                ),
              ],
            ),
          ),
        if (short) ...[
          const SizedBox(height: 4),
          Text(
            'This is less than your bills (${_money(plannedBills)}), so all '
            'of it goes to ${needs.name}.',
            key: const ValueKey('payday-short-note'),
            style: setupMuted(context, 13).copyWith(color: colors.danger),
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _payBackCard(double amount, double owed) {
    final colors = context.kColors;
    final summary = widget.summary;
    final plan = summary.plan!;
    final ranOut = [
      for (final part in plan.parts)
        if ((summary.owedByPart[part.key] ?? 0) > 0) part.name,
    ];
    final shares = splitAmounts(
      amount,
      plan.parts,
      plannedPay: plan.monthlyIncome,
    );

    return SetupCard(
      key: const ValueKey('payback-card'),
      borderColor: colors.success.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: colors.successTint,
                child: Icon(
                  Icons.join_inner_rounded,
                  size: 20,
                  color: colors.success,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pay back ${_short(owed)} to ${summary.savings?.name}?',
                      style: setupStrong(context, 16),
                    ),
                    Text(
                      'You used it last month when '
                      '${ranOut.isEmpty ? 'your money' : ranOut.join(' and ')} '
                      'ran out.',
                      style: setupMuted(context, 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'THIS MONTH\'S SPLIT',
            style: setupMuted(
              context,
              11,
            ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
          ),
          for (final (i, part) in plan.parts.indexed)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: part.isSavings ? colors.successTint : colors.canvas,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: part.isSavings
                      ? colors.success.withValues(alpha: 0.5)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(part.name, style: setupStrong(context, 14)),
                  ),
                  Text(
                    _short(
                      shares[i] +
                          (part.isSavings ? owed : 0) -
                          (summary.owedByPart[part.key] ?? 0),
                    ),
                    key: ValueKey('payback-preview-${part.key}'),
                    style: setupStrong(context, 14),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          PillButton(
            label: 'Yes, pay it back',
            isLoading: _saving,
            onPressed: _saving ? null : () => _confirm(payBack: true),
          ),
          const SizedBox(height: 8),
          PillButton(
            label: 'Not this time',
            variant: PillButtonVariant.secondary,
            onPressed: _saving ? null : () => _confirm(payBack: false),
          ),
        ],
      ),
    );
  }
}

/// Stands in for the payday card after "Not yet". Nothing is recorded; the
/// money still held in the parts keeps showing.
class PayWaitingCard extends ConsumerWidget {
  const PayWaitingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SetupCard(
      key: const ValueKey('pay-waiting-card'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Waiting for your pay',
              style: setupStrong(context, 14),
            ),
          ),
          TextButton(
            key: const ValueKey('pay-waiting-got-it'),
            onPressed: () => ref.read(payPutOffProvider.notifier).state = null,
            child: const Text('I got paid'),
          ),
        ],
      ),
    );
  }
}

/// The hero: what is left to spend, and what that is a day.
class LeftToSpendCard extends StatelessWidget {
  const LeftToSpendCard({
    super.key,
    required this.summary,
    required this.isVisible,
    required this.onToggleVisibility,
    required this.onExplain,
  });

  final SplitSummary summary;
  final bool isVisible;
  final VoidCallback onToggleVisibility;
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final left = summary.spendable;
    final spent = summary.spending?.spent ?? summary.spentThisPeriod;
    final total = left + spent;
    final share = total > 0 ? (left / total).clamp(0.0, 1.0) : 0.0;
    final usedUp = summary.isPaid && CurrencyFormatter.isZero(left);
    final low =
        summary.isPaid && !usedUp && (summary.runsOutOn != null || share < 0.2);
    final badge = usedUp
        ? 'Used up'
        : low
        ? 'Running low'
        : null;
    final tone = usedUp ? colors.danger : colors.warning;
    // Rounded down: the days must never add up to more than there is.
    final aDay = (CurrencyFormatter.toCentavos(left) ~/ summary.daysLeft) / 100;
    String shown(double value) => isVisible ? _short(value) : '₱•••••';

    return SetupCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // The label and its "?" stay together; the eye sits far right.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'PERSONAL SPENDING',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: setupMuted(context, 12).copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    // Hidden amounts stay hidden in the sum too.
                    isVisible && summary.isPaid
                        ? FormulaExamples.leftToSpend(left, spent)
                        : Formulas.leftToSpend,
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('left-to-spend-visibility'),
                tooltip: isVisible ? 'Hide amounts' : 'Show amounts',
                visualDensity: VisualDensity.compact,
                onPressed: onToggleVisibility,
                icon: Icon(
                  isVisible
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  hint: 'Shows how this is worked out',
                  child: InkWell(
                    onTap: onExplain,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: shown(left),
                              style: setupDisplay(context, 40),
                            ),
                            TextSpan(
                              text: '  of ${shown(total)}',
                              style: setupMuted(context, 14),
                            ),
                          ],
                        ),
                        key: const ValueKey('left-to-spend-amount'),
                      ),
                    ),
                  ),
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('left-to-spend-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    badge,
                    style: setupStrong(context, 12).copyWith(color: tone),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SplitBar(shares: [(colors.textPrimary, share * 100)]),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.calendar_today_outlined,
                size: 18,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  !summary.isPaid
                      ? 'Confirm your pay to see your daily amount.'
                      : 'About ${shown(aDay)} a day until '
                            '${_day(summary.periodEnd)}',
                  key: const ValueKey('left-to-spend-daily'),
                  style: setupStrong(context, 14),
                ),
              ),
              if (summary.isPaid)
                isVisible
                    ? FormulaExamples.perDay(left, summary.daysLeft, aDay)
                    : Formulas.perDay,
            ],
          ),
          if (summary.spentToday > 0)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 2),
              child: Text(
                'Spent today ${shown(summary.spentToday)}',
                style: setupMuted(context, 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown while money taken from Savings has not been given back.
class SavingsUsedCard extends ConsumerWidget {
  const SavingsUsedCard({super.key, required this.summary});

  final SplitSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final savings = summary.savings!;
    final owed = _short(summary.owedToSavings);
    return SetupCard(
      key: const ValueKey('savings-used-card'),
      borderColor: colors.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'You used $owed of your ${savings.name.toLowerCase()}',
                  style: setupStrong(context, 15),
                ),
              ),
              FormulaExamples.payBack([
                for (final value in summary.owedByPart.values)
                  if (value > 0) value,
              ], summary.owedToSavings),
            ],
          ),
          Text(
            '${savings.name}: ${_short(savings.left)} left',
            style: setupMuted(context, 13),
          ),
          SwitchListTile(
            key: const ValueKey('pay-back-switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Pay it back on ${_day(summary.periodEnd)}',
              style: setupStrong(context, 14),
            ),
            subtitle: Text(
              'We will put $owed back into ${savings.name} on payday.',
              style: setupMuted(context, 12),
            ),
            value: summary.payBackOn,
            onChanged: (on) => _attempt(
              context,
              () => ref.read(splitActionsProvider).setPayBack(on),
            ),
          ),
        ],
      ),
    );
  }
}

/// A part with less money than its bills or spending need. The user picks which
/// part makes up the difference.
class ShortPartCard extends ConsumerWidget {
  const ShortPartCard({super.key, required this.summary, required this.part});

  final SplitSummary summary;
  final SplitPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final short = -part.left;
    final sources = [
      for (final p in summary.parts)
        if (p.key != part.key && p.left > 0) p,
    ];
    return SetupCard(
      key: ValueKey('short-${part.key}'),
      borderColor: colors.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${part.name} is short by ${_money(short)}',
                  style: setupStrong(context, 15),
                ),
              ),
              FormulaExamples.partShort(part.balance, part.reserved),
            ],
          ),
          Text(
            sources.isEmpty
                ? 'Add money, or move a bill to next month.'
                : 'Choose where to take it from.',
            style: setupMuted(context, 13),
          ),
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final source in sources)
                  OutlinedButton(
                    onPressed: () => _attempt(
                      context,
                      () => ref
                          .read(splitActionsProvider)
                          .move(
                            fromKey: source.key,
                            toKey: part.key,
                            amount: short < source.left ? short : source.left,
                          ),
                    ),
                    child: Text('${source.name} (${_short(source.left)})'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// How much went out this month, on what, and where this pace leads.
class SpendingHabitsCard extends StatelessWidget {
  const SpendingHabitsCard({
    super.key,
    required this.summary,
    required this.onSeeAll,
  });

  final SplitSummary summary;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final spent = summary.spentThisPeriod;
    // The same palette as the split on Home.
    final shades = [
      colors.textPrimary,
      colors.partSavings,
      colors.partExtras,
      colors.textSecondary,
    ];
    final top = summary.byCategory.take(3).toList();
    final rest = summary.byCategory
        .skip(3)
        .fold<double>(0, (sum, c) => sum + c.total);
    final rows = [
      for (var i = 0; i < top.length; i++)
        (shades[i], top[i].name, top[i].total),
      if (rest > 0) (shades[3], 'Everything else', rest),
    ];
    final runsOut = summary.runsOutOn;

    final card = SetupCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: _short(spent), style: setupDisplay(context, 26)),
                TextSpan(
                  text: '  spent this month',
                  style: setupMuted(context, 13),
                ),
              ],
            ),
            key: const ValueKey('spent-this-month'),
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            Text(
              'Nothing spent yet this month.',
              style: setupMuted(context, 14),
            )
          else ...[
            SplitBar(
              shares: [
                for (final (color, _, total) in rows)
                  (color, spent > 0 ? total / spent * 100 : 0),
              ],
            ),
            for (final (color, name, total) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(name, style: setupMuted(context, 14))),
                    Text(_short(total), style: setupStrong(context, 14)),
                  ],
                ),
              ),
          ],
          if (runsOut != null) ...[
            const SizedBox(height: 12),
            SetupCard(
              key: const ValueKey('pace-warning'),
              borderColor: colors.warning,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'At this pace, your money runs out around '
                          '${_day(runsOut)}.',
                          style: setupStrong(context, 14),
                        ),
                      ),
                      FormulaExamples.spendingPace(
                        summary.spendable,
                        summary.pace,
                        runsOut,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'That is ${_days(summary.periodEnd.difference(runsOut).inDays)} '
                    'before payday. You spend about '
                    '${_short(summary.pace)} a day, and only '
                    '${_short(summary.spendable)} is left. Try to keep it near '
                    '${_short((CurrencyFormatter.toCentavos(summary.spendable) ~/ summary.daysLeft) / 100)} '
                    'a day.',
                    style: setupMuted(context, 13),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          TextButton(
            onPressed: onSeeAll,
            child: const Text('See where it went'),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Text('Spending habits', style: setupStrong(context, 16)),
            ),
            FormulaExamples.spent([
              for (final category in summary.byCategory) category.total,
            ], spent),
          ],
        ),
        const SizedBox(height: 2),
        card,
      ],
    );
  }

  static String _days(int n) => n == 1 ? '1 day' : '$n days';
}

/// Each part of this month's pay: what is still in it, out of what it got.
class MoneyThisMonthCard extends ConsumerWidget {
  const MoneyThisMonthCard({
    super.key,
    required this.summary,
    required this.isVisible,
    required this.onExplain,
  });

  final SplitSummary summary;
  final bool isVisible;
  final VoidCallback onExplain;

  static const double _leftWidth = 100;
  static const double _totalWidth = 82;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final pay = summary.payAmount ?? summary.plan!.monthlyIncome;
    final shares = splitAmounts(
      pay,
      summary.parts,
      plannedPay: summary.plan!.monthlyIncome,
    );
    final left =
        summary.parts.fold<int>(
          0,
          (sum, p) => sum + CurrencyFormatter.toCentavos(p.balance),
        ) /
        100;
    String shown(double value) => isVisible ? _money(value) : '₱•••••';

    // Bills are paid once nothing is held for them and one was paid.
    final billsPaid =
        ref
            .watch(billsProvider)
            .valueOrNull
            ?.any(
              (bill) =>
                  (bill.bucketKey == null || bill.bucketKey == kNeeds) &&
                  bill.status.trim().toLowerCase() == 'paid' &&
                  !bill.dueDate.isBefore(summary.periodStart) &&
                  bill.dueDate.isBefore(summary.periodEnd),
            ) ??
        false;

    Widget amount(String text, double width, TextStyle style, {Key? key}) =>
        SizedBox(
          width: width,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(text, key: key, style: style),
          ),
        );
    TextStyle heading(Color color) => setupMuted(
      context,
      11,
    ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1, color: color);

    Widget row(SplitPart part, int index) {
      final color = partColor(context, part.kind, index);
      final share = shares[index];
      final full = share > 0
          ? (part.balance / share).clamp(0.0, 1.0)
          : (part.balance > 0 ? 1.0 : 0.0);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(part.name, style: setupStrong(context, 14)),
                      if (part.isNeeds && billsPaid && part.reserved <= 0)
                        Container(
                          key: const ValueKey('money-bills-paid'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.textSecondary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Paid', style: setupStrong(context, 11)),
                              const SizedBox(width: 3),
                              Icon(
                                Icons.check_rounded,
                                size: 12,
                                color: colors.textPrimary,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                amount(
                  shown(part.balance),
                  _leftWidth,
                  setupStrong(
                    context,
                    15,
                  ).copyWith(color: part.balance < 0 ? colors.danger : null),
                  key: ValueKey('money-left-${part.key}'),
                ),
                amount(
                  shown(share),
                  _totalWidth,
                  setupMuted(context, 12),
                  key: ValueKey('money-total-${part.key}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 20),
              child: SplitBar(shares: [(color, full * 100)], height: 5),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Your money this month',
                style: setupStrong(context, 16),
              ),
            ),
            isVisible
                ? FormulaExamples.moneyThisMonth([
                    for (final (i, part) in summary.parts.indexed)
                      (name: part.name, left: part.balance, total: shares[i]),
                  ], left)
                : Formulas.moneyThisMonth,
          ],
        ),
        const SizedBox(height: 2),
        SetupCard(
          key: const ValueKey('money-this-month'),
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          amount(
                            'LEFT',
                            _leftWidth,
                            heading(colors.textPrimary),
                          ),
                          amount(
                            'TOTAL',
                            _totalWidth,
                            heading(colors.textMuted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final (i, part) in summary.parts.indexed) ...[
                        Divider(height: 1, color: colors.divider),
                        row(part, i),
                      ],
                    ],
                  ),
                ),
                Container(
                  color: colors.textPrimary.withValues(alpha: 0.07),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Total', style: setupStrong(context, 14)),
                      ),
                      amount(
                        shown(left),
                        _leftWidth + 20,
                        setupDisplay(context, 19),
                        key: const ValueKey('money-left-total'),
                      ),
                      amount(
                        shown(pay),
                        _totalWidth,
                        setupMuted(context, 12),
                        key: const ValueKey('money-total-total'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (summary.pending != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Your new split starts on '
              '${_day(summary.pending!.effectiveFrom)}.',
              textAlign: TextAlign.center,
              style: setupMuted(context, 12),
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (summary.parts.any((p) => p.left > 0))
              TextButton(
                key: const ValueKey('move-money'),
                onPressed: () => _moveMoney(context, ref),
                child: const Text('Move money'),
              ),
            TextButton(
              key: const ValueKey('how-we-got-this'),
              onPressed: onExplain,
              child: const Text('How we got this'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _moveMoney(BuildContext context, WidgetRef ref) async {
    final move = await showMoveMoneySheet(context, summary);
    if (move == null || !context.mounted) return;
    await _attempt(
      context,
      () => ref
          .read(splitActionsProvider)
          .move(
            fromKey: move.from.key,
            toKey: move.to.key,
            amount: move.amount,
          ),
      done:
          'Moved ${_short(move.amount)} from ${move.from.name} to '
          '${move.to.name}.',
    );
  }
}

/// Every number on Home as a worked sum with the user's own amounts.
Future<void> showSplitExplanation(BuildContext context, SplitSummary summary) {
  final plan = summary.plan!;
  final pay = summary.payAmount ?? plan.monthlyIncome;
  final shares = splitAmounts(pay, plan.parts, plannedPay: plan.monthlyIncome);
  final sections = <(String, List<String>)>[
    (
      'Each part of your pay',
      [
        for (final (i, p) in plan.parts.indexed)
          pay == plan.monthlyIncome
              ? '${p.name}: ${_money(pay)} × ${percentText(p.percent)}% = '
                    '${_money(shares[i])}'
              : '${p.name}: ${_money(shares[i])}',
      ],
    ),
    if (summary.isPaid)
      (
        'What is left in each part',
        [
          for (final p in summary.parts)
            p.reserved > 0
                ? '${p.name}: ${_money(p.balance)} − '
                      '${_money(p.reserved)} bills = ${_money(p.left)}'
                : '${p.name}: ${_money(p.left)}',
        ],
      ),
    if (summary.isPaid)
      (
        'Personal spending',
        [
          '${_money(summary.spendable)} left in this part',
          'Other parts are not counted.',
        ],
      ),
    if (summary.isPaid)
      (
        'About a day',
        [
          '${_money(summary.spendable)} ÷ ${summary.daysLeft} days = '
              '${_money((CurrencyFormatter.toCentavos(summary.spendable) ~/ summary.daysLeft) / 100)}',
        ],
      ),
    if (summary.runsOutOn != null)
      (
        'When it runs out',
        [
          '${_money(summary.spendable)} ÷ ${_money(summary.pace)} a day = '
              'until ${_day(summary.runsOutOn!)}',
        ],
      ),
  ];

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
          Text('How we got this', style: setupDisplay(sheetContext, 22)),
          for (final (title, lines) in sections) ...[
            const SizedBox(height: 16),
            Text(title, style: setupStrong(sheetContext, 15)),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(line, style: setupMuted(sheetContext, 14)),
              ),
          ],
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
