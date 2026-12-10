import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/kasya_verdict.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';

TextStyle _title(BuildContext context) => GoogleFonts.bricolageGrotesque(
  fontSize: 22,
  fontWeight: FontWeight.w700,
  color: context.kColors.textPrimary,
);

TextStyle _strong(BuildContext context, double size, [Color? color]) =>
    GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? context.kColors.textPrimary,
    );

TextStyle _muted(BuildContext context, double size) => GoogleFonts.dmSans(
  fontSize: size,
  height: 1.4,
  color: context.kColors.textSecondary,
);

/// What is typed for the item's name. Null when the sheet is closed.
Future<String?> askItemName(BuildContext context, String name) =>
    showKasyabaSheet<String>(
      context: context,
      builder: (_) => _AskSheet(
        title: 'Item name',
        initial: name,
        fieldKey: const ValueKey('kasya-name-field'),
        maxLength: 60,
        // An empty name takes the name off again.
        accepts: (_) => true,
      ),
    );

/// A number of months from 2 to [max]. Null when the sheet is closed.
Future<int?> askMonths(
  BuildContext context, {
  required int max,
  int? initial,
}) async {
  final typed = await showKasyabaSheet<String>(
    context: context,
    builder: (_) => _AskSheet(
      title: 'How many months?',
      initial: initial == null ? '' : '$initial',
      fieldKey: const ValueKey('kasya-months'),
      hint: 'e.g. 24',
      suffix: 'months',
      maxLength: 2,
      digitsOnly: true,
      accepts: (text) {
        final months = int.tryParse(text) ?? 0;
        return months >= 2 && months <= max;
      },
    ),
  );
  return typed == null ? null : int.tryParse(typed);
}

/// One field and "Done".
class _AskSheet extends StatefulWidget {
  const _AskSheet({
    required this.title,
    required this.initial,
    required this.fieldKey,
    required this.maxLength,
    required this.accepts,
    this.hint,
    this.suffix,
    this.digitsOnly = false,
  });

  final String title;
  final String initial;
  final Key fieldKey;
  final int maxLength;
  final bool Function(String) accepts;
  final String? hint;
  final String? suffix;
  final bool digitsOnly;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final text = _text.text.trim();
    if (widget.accepts(text)) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    OutlineInputBorder pill(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide(color: color),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppSheet(
        color: colors.card,
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: _title(context)),
            const SizedBox(height: 14),
            TextField(
              key: widget.fieldKey,
              controller: _text,
              autofocus: true,
              maxLength: widget.maxLength,
              keyboardType: widget.digitsOnly ? TextInputType.number : null,
              inputFormatters: [
                if (widget.digitsOnly) FilteringTextInputFormatter.digitsOnly,
              ],
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _done(),
              style: _strong(context, 16),
              decoration: InputDecoration(
                counterText: '',
                filled: false,
                hintText: widget.hint,
                hintStyle: _muted(context, 15),
                suffixIcon: widget.suffix == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(right: 18),
                        child: Text(widget.suffix!, style: _muted(context, 14)),
                      ),
                suffixIconConstraints: const BoxConstraints(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                enabledBorder: pill(colors.cardBorderStrong),
                focusedBorder: pill(colors.textPrimary),
              ),
            ),
            const SizedBox(height: 14),
            PillButton(
              label: 'Done',
              height: 54,
              onPressed: widget.accepts(_text.text.trim()) ? _done : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Which part to pay from, with what each has in it now. Returns its key.
Future<String?> pickPayFrom(
  BuildContext context, {
  required List<SplitPart> parts,
  required String selectedKey,
}) => showKasyabaSheet<String>(
  context: context,
  builder: (sheetContext) => AppSheet(
    color: sheetContext.kColors.card,
    padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Pay from', style: _title(sheetContext)),
        const SizedBox(height: 6),
        for (final part in parts)
          ListTile(
            key: ValueKey('kasya-from-${part.key}'),
            contentPadding: EdgeInsets.zero,
            title: Text(part.name, style: _strong(sheetContext, 15)),
            subtitle: Text(
              '${CurrencyFormatter.format(part.left)} in it now',
              style: _muted(sheetContext, 13),
            ),
            trailing: part.key == selectedKey
                ? Icon(
                    Icons.check_circle_rounded,
                    color: sheetContext.kColors.textPrimary,
                  )
                : null,
            onTap: () => Navigator.of(sheetContext).pop(part.key),
          ),
      ],
    ),
  ),
);

/// "What is KasyaBa?": how to use it and what each answer means.
Future<void> showKasyaHelp(
  BuildContext context, {
  required String spending,
  required String savings,
}) => showKasyabaSheet<void>(
  context: context,
  builder: (sheetContext) {
    final colors = sheetContext.kColors;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Text(
        text,
        style: _strong(
          sheetContext,
          12,
          colors.textSecondary,
        ).copyWith(letterSpacing: 1.2),
      ),
    );

    Widget step(int number, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.textSecondary.withValues(alpha: 0.18),
            ),
            child: Text('$number', style: _strong(sheetContext, 13)),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: _strong(sheetContext, 14))),
        ],
      ),
    );

    Widget answer(String title, Color color, String meaning) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 102,
            child: Text(title, style: _strong(sheetContext, 14, color)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(meaning, style: _muted(sheetContext, 13))),
        ],
      ),
    );

    return AppSheet(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('What is KasyaBa?', style: _title(sheetContext)),
              ),
              IconButton(
                tooltip: 'Close',
                style: IconButton.styleFrom(
                  backgroundColor: colors.textSecondary.withValues(alpha: 0.18),
                ),
                onPressed: () => Navigator.of(sheetContext).pop(),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          Text(
            'Check before you buy. It tells you if a purchase fits your money.',
            style: _muted(sheetContext, 14),
          ),
          heading('HOW TO USE'),
          step(1, 'Type the price and what it is.'),
          step(2, 'Choose Pay in full or Installment.'),
          step(3, 'Pick where the money comes from: $spending or $savings.'),
          step(4, 'Tap Check it.'),
          heading('WHAT THE ANSWER MEANS'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: colors.canvas.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                answer(
                  'Kasya',
                  colors.success,
                  'You can buy it and still have enough.',
                ),
                answer(
                  'Medyo kasya',
                  colors.warning,
                  'You can, but it uses a big part of your money.',
                ),
                answer(
                  'Hindi kasya',
                  colors.danger,
                  'Not enough money right now.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Your bills are never used for this check.',
                  style: _muted(sheetContext, 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PillButton(
            label: 'Got it',
            height: 54,
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    );
  },
);

/// One step of the sum: what it is, how it is worked out and what it comes to.
class KasyaStep {
  const KasyaStep(this.label, this.working, this.value, {this.color});

  final String label;
  final String working;
  final String value;
  final Color? color;
}

/// "How did we get this?": the sum, then the rule with this answer marked.
Future<void> showKasyaBreakdown(
  BuildContext context, {
  required List<KasyaStep> steps,
  required KasyaVerdict verdict,
  required String partName,
  List<String> notes = const [],
}) => showKasyabaSheet<void>(
  context: context,
  builder: (sheetContext) {
    final colors = sheetContext.kColors;

    Widget step(int number, KasyaStep step) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.textSecondary.withValues(alpha: 0.18),
            ),
            child: Text('$number', style: _strong(sheetContext, 11)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step.label, style: _muted(sheetContext, 12)),
                Text(step.working, style: _strong(sheetContext, 13)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(step.value, style: _strong(sheetContext, 15, step.color)),
        ],
      ),
    );

    Widget rule(KasyaVerdict rule, String title, Color color, String meaning) =>
        Container(
          key: rule == verdict ? const ValueKey('kasya-rule-chosen') : null,
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: rule == verdict ? color.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: rule == verdict
                  ? color.withValues(alpha: 0.6)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 92,
                child: Text(title, style: _strong(sheetContext, 12.5, color)),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(meaning, style: _muted(sheetContext, 12.5))),
            ],
          ),
        );

    return AppSheet(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('How did we get this?', style: _title(sheetContext)),
          const SizedBox(height: 6),
          for (final (i, one) in steps.indexed) ...[
            step(i + 1, one),
            Divider(height: 1, color: colors.divider),
          ],
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(note, style: _muted(sheetContext, 12.5)),
            ),
          const SizedBox(height: 14),
          Text(
            'HOW WE DECIDE',
            style: _strong(
              sheetContext,
              12,
              colors.textSecondary,
            ).copyWith(letterSpacing: 1.2),
          ),
          const SizedBox(height: 8),
          rule(
            KasyaVerdict.kasya,
            'Kasya',
            colors.success,
            'Half or more of your $partName is left.',
          ),
          rule(
            KasyaVerdict.medyoKasya,
            'Medyo kasya',
            colors.partSavings,
            'Less than half of your $partName is left.',
          ),
          rule(
            KasyaVerdict.hindiKasya,
            'Hindi kasya',
            colors.danger,
            'It costs more than your $partName.',
          ),
          const SizedBox(height: 12),
          PillButton(
            label: 'Got it',
            height: 54,
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    );
  },
);
