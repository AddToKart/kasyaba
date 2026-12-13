import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/kasyaba_color_scheme.dart';
import '../../core/providers/allocation_provider.dart';
import '../../core/utils/split_math.dart';

/// One line saying which part of the pay a Plan page's money comes out of.
class PartNote extends ConsumerWidget {
  const PartNote.bills({super.key}) : _kind = kNeeds;
  const PartNote.goals({super.key}) : _kind = kSavings;

  final String _kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final part = ref.watch(allocationProvider).valueOrNull?.partOfKind(_kind);
    if (part == null) return const SizedBox.shrink();
    final colors = context.kColors;
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: colors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _kind == kNeeds
                  ? 'Bills only remind you of due dates. Marking one as paid '
                        'does not take money from your ${part.name}: record '
                        'the payment as an expense in Activity.'
                  : 'Goals are paid from your ${part.name}. Nothing is taken '
                        'until you tap Deposit.',
              key: ValueKey('part-note-$_kind'),
              style: GoogleFonts.dmSans(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
