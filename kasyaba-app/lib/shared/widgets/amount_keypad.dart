import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../app/theme/app_motion.dart';
import '../../app/theme/kasyaba_color_scheme.dart';

const String kAmountBackspace = 'backspace';

/// Largest whole-peso length the keypad accepts (₱999,999,999).
const int _maxWholeDigits = 9;

/// Applies one keypad press to a raw amount such as `1250.5`. Presses that
/// would make an invalid amount are ignored.
String applyAmountKey(String current, String key) {
  if (key == kAmountBackspace) {
    return current.isEmpty ? current : current.substring(0, current.length - 1);
  }
  if (key == '.') {
    if (current.contains('.')) return current;
    return current.isEmpty ? '0.' : '$current.';
  }
  final dot = current.indexOf('.');
  if (dot >= 0) {
    return current.length - dot > 2 ? current : '$current$key';
  }
  if (current == '0') return key;
  return current.length >= _maxWholeDigits ? current : '$current$key';
}

/// Formats a raw keypad amount with thousands separators, keeping whatever has
/// been typed after the decimal point.
String formatAmountInput(String raw) {
  if (raw.isEmpty) return '0';
  final parts = raw.split('.');
  final whole = NumberFormat('#,##0', 'en_PH').format(
    int.tryParse(parts.first) ?? 0,
  );
  return parts.length > 1 ? '$whole.${parts[1]}' : whole;
}

class AmountKeypad extends StatelessWidget {
  final ValueChanged<String> onKey;

  /// Surface behind each key; defaults to the card color.
  final Color? keyColor;

  const AmountKeypad({super.key, required this.onKey, this.keyColor});

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['.', '0', kAmountBackspace],
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Column(
      children: [
        for (final row in _rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: row[i] == kAmountBackspace ? 'Delete' : row[i],
                      excludeSemantics: true,
                      child: Material(
                        color: keyColor ?? colors.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: colors.cardBorder),
                        ),
                        child: InkWell(
                          key: ValueKey('keypad-${row[i]}'),
                          customBorder: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          onTap: () {
                            AppHaptics.selectionClick();
                            onKey(row[i]);
                          },
                          child: SizedBox(
                            height: 48,
                            child: Center(
                              child: row[i] == kAmountBackspace
                                  ? Icon(
                                      Icons.backspace_outlined,
                                      size: 20,
                                      color: colors.textPrimary,
                                    )
                                  : Text(
                                      row[i],
                                      style: GoogleFonts.dmSans(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
