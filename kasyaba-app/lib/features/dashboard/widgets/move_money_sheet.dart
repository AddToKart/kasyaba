import 'package:flutter/material.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../setup/widgets/setup_widgets.dart';
import '../../transactions/widgets/category_picker_sheet.dart'
    show CategoryChoicePill;

/// Money to move from one part to another.
class MoneyMove {
  const MoneyMove(this.from, this.to, this.amount);

  final SplitPart from;
  final SplitPart to;
  final double amount;
}

/// Lets the user put money that is left over wherever they want it. Money held
/// for bills is never offered. Returns null when cancelled.
Future<MoneyMove?> showMoveMoneySheet(
  BuildContext context,
  SplitSummary summary,
) => showModalBottomSheet<MoneyMove>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _MoveMoneySheet(summary: summary),
);

class _MoveMoneySheet extends StatefulWidget {
  const _MoveMoneySheet({required this.summary});

  final SplitSummary summary;

  @override
  State<_MoveMoneySheet> createState() => _MoveMoneySheetState();
}

class _MoveMoneySheetState extends State<_MoveMoneySheet> {
  final _amount = TextEditingController();

  late final List<SplitPart> _sources = [
    for (final p in widget.summary.parts)
      if (p.left > 0) p,
  ];

  /// Spending money first: taking from Savings is the exception.
  late SplitPart _from = _sources.firstWhere(
    (p) => !p.isSavings,
    orElse: () => _sources.first,
  );
  late SplitPart _to = _targets.firstWhere(
    (p) => p.isSavings,
    orElse: () => _targets.first,
  );

  List<SplitPart> get _targets => [
    for (final p in widget.summary.parts)
      if (p.key != _from.key) p,
  ];

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double get _value =>
      double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    String money(double v) => CurrencyFormatter.format(v);
    final tooMuch =
        CurrencyFormatter.toCentavos(_value) >
        CurrencyFormatter.toCentavos(_from.left);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppSheet(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Move money', style: setupDisplay(context, 22)),
            const SizedBox(height: 14),
            PartChoices(
              label: 'From',
              parts: _sources,
              selected: _from,
              keyPrefix: 'move-from',
              text: (p) => '${p.name} · ${money(p.left)}',
              onPick: (p) => setState(() {
                _from = p;
                if (_to.key == p.key) _to = _targets.first;
              }),
            ),
            const SizedBox(height: 14),
            PartChoices(
              label: 'To',
              parts: _targets,
              selected: _to,
              keyPrefix: 'move-to',
              text: (p) => p.name,
              onPick: (p) => setState(() => _to = p),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('move-amount'),
              controller: _amount,
              keyboardType: kAmountKeyboard,
              inputFormatters: [currencyAmountInputFormatter],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: '₱ ',
                errorText: tooMuch
                    ? '${_from.name} only has ${money(_from.left)}.'
                    : null,
              ),
            ),
            if (_from.isSavings || _from.isNeeds) ...[
              const SizedBox(height: 8),
              Text(
                touchWarning(_from),
                key: const ValueKey('move-warning'),
                style: setupMuted(context, 13).copyWith(color: colors.warning),
              ),
            ],
            const SizedBox(height: 16),
            PillButton(
              label: 'Move',
              onPressed: _value > 0 && !tooMuch
                  ? () =>
                        Navigator.of(context).pop(MoneyMove(_from, _to, _value))
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// What the user is told when they take money out of Savings or Recurring
/// bills. It is a warning only. Moving the money is always their choice.
String touchWarning(SplitPart from) => from.isSavings
    ? 'You are using your ${from.name}. You can, but Home will warn you until '
          'you add income to ${from.name} or move the money back.'
    : '${from.name} is money you set aside. You can still move it.';

/// A labelled row of parts to pick one from.
class PartChoices extends StatelessWidget {
  const PartChoices({
    super.key,
    required this.label,
    required this.parts,
    required this.selected,
    required this.keyPrefix,
    required this.text,
    required this.onPick,
  });

  final String label;
  final List<SplitPart> parts;
  final SplitPart selected;
  final String keyPrefix;
  final String Function(SplitPart) text;
  final ValueChanged<SplitPart> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: setupStrong(context, 13)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final part in parts)
            CategoryChoicePill(
              key: ValueKey('$keyPrefix-${part.key}'),
              label: text(part),
              isSelected: part.key == selected.key,
              onTap: () => onPick(part),
            ),
        ],
      ),
    ],
  );
}
