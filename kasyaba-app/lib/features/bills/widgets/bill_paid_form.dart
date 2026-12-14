import 'package:flutter/material.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../dashboard/widgets/move_money_sheet.dart' show PartChoices;
import '../../setup/widgets/setup_widgets.dart';

/// Marking a reminder paid: tap "Mark as Paid", type how much was paid, choose
/// the part it came out of, then Save. That amount is taken from the part, so
/// Home goes down by it. Without a split there is no part to take it from, so
/// the reminder is only moved to Paid.
class BillPaidForm extends StatefulWidget {
  const BillPaidForm({
    super.key,
    required this.parts,
    required this.enabled,
    required this.onSave,
  });

  final List<SplitPart> parts;
  final bool enabled;

  /// Saves the payment. Returns false when it did not go through.
  final Future<bool> Function(double? amount, SplitPart? from) onSave;

  @override
  State<BillPaidForm> createState() => _BillPaidFormState();
}

class _BillPaidFormState extends State<BillPaidForm> {
  final _amount = TextEditingController();
  bool _open = false;
  bool _saving = false;
  late SplitPart? _from = widget.parts.isEmpty
      ? null
      : widget.parts.firstWhere(
          (p) => p.isNeeds,
          orElse: () => widget.parts.first,
        );

  double get _value =>
      double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(double? amount, SplitPart? from) async {
    setState(() => _saving = true);
    final done = await widget.onSave(amount, from);
    if (!done && mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    // No split yet: nothing to take it from.
    if (widget.parts.isEmpty) {
      return PillButton(
        key: const ValueKey('bill-mark-paid'),
        label: 'Mark as Paid',
        isLoading: _saving,
        onPressed: widget.enabled && !_saving ? () => _save(null, null) : null,
      );
    }
    if (!_open) {
      return PillButton(
        key: const ValueKey('bill-mark-paid'),
        label: 'Mark as Paid',
        onPressed: widget.enabled ? () => setState(() => _open = true) : null,
      );
    }
    final from = _from!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('How much did you pay?', style: setupStrong(context, 15)),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('bill-paid-amount'),
          controller: _amount,
          autofocus: true,
          keyboardType: kAmountKeyboard,
          inputFormatters: [currencyAmountInputFormatter],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Amount paid',
            prefixText: '₱ ',
          ),
        ),
        const SizedBox(height: 14),
        PartChoices(
          label: 'From',
          parts: widget.parts,
          selected: from,
          keyPrefix: 'bill-from',
          text: (p) => '${p.name} · ${CurrencyFormatter.format(p.left)}',
          onPick: (p) => setState(() => _from = p),
        ),
        const SizedBox(height: 8),
        Text(
          'This is taken from ${from.name}.',
          key: const ValueKey('bill-paid-note'),
          style: setupMuted(context, 12).copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 16),
        PillButton(
          key: const ValueKey('bill-paid-save'),
          label: 'Save',
          isLoading: _saving,
          onPressed: _value > 0 && !_saving
              ? () => _save(_value, from)
              : null,
        ),
      ],
    );
  }
}
