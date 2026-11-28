import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../app/theme/kasyaba_color_scheme.dart';
import 'app_sheet.dart';
import 'pill_button.dart';

/// Year and month grid. Returns the first day of the picked month, or null.
/// Future months stay selectable because planned entries live there.
Future<DateTime?> showMonthPickerSheet(
  BuildContext context, {
  required DateTime selected,
}) {
  return showKasyabaSheet<DateTime>(
    context: context,
    builder: (_) => _MonthPickerSheet(selected: selected),
  );
}

class _MonthPickerSheet extends StatefulWidget {
  final DateTime selected;

  const _MonthPickerSheet({required this.selected});

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  late int _year = widget.selected.year;
  late int _month = widget.selected.month;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    TextStyle strong(double size, [Color? color]) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color ?? colors.textPrimary,
    );

    return AppSheet(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Select month', style: strong(19))),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: colors.textPrimary),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.outlined(
                tooltip: 'Previous year',
                onPressed: () => setState(() => _year--),
                icon: Icon(
                  Icons.chevron_left_rounded,
                  color: colors.textPrimary,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Text('$_year', style: strong(18)),
              ),
              IconButton.outlined(
                tooltip: 'Next year',
                onPressed: () => setState(() => _year++),
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var row = 0; row < 3; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  for (var column = 0; column < 4; column++) ...[
                    if (column > 0) const SizedBox(width: 8),
                    Expanded(child: _cell(row * 4 + column + 1, strong)),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 8),
          PillButton(
            label: 'Show ${DateFormat('MMMM').format(DateTime(_year, _month))}',
            onPressed: () =>
                Navigator.of(context).pop(DateTime(_year, _month)),
          ),
        ],
      ),
    );
  }

  Widget _cell(int month, TextStyle Function(double, [Color?]) strong) {
    final colors = context.kColors;
    final isSelected = month == _month;
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _month = month),
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? colors.primaryButton : null,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.cardBorderStrong),
          ),
          child: Text(
            DateFormat('MMM').format(DateTime(_year, month)),
            style: strong(14, isSelected ? colors.onPrimaryButton : null),
          ),
        ),
      ),
    );
  }
}
