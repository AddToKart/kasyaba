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

    Widget choices(
      String label,
      List<SplitPart> parts,
      SplitPart selected,
      String keyPrefix,
      String Function(SplitPart) text,
      void Function(SplitPart) onPick,
    ) => Column(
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
                onTap: () => setState(() => onPick(part)),
              ),
          ],
        ),
      ],
    );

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
            choices(
              'From',
              _sources,
              _from,
              'move-from',
              (p) => '${p.name} · ${money(p.left)}',
              (p) {
                _from = p;
                if (_to.key == p.key) _to = _targets.first;
              },
            ),
            const SizedBox(height: 14),
            choices(
              'To',
              _targets,
              _to,
              'move-to',
              (p) => p.name,
              (p) => _to = p,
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
            if (_from.isSavings) ...[
              const SizedBox(height: 8),
              Text(
                'You will be asked to pay it back on payday.',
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
