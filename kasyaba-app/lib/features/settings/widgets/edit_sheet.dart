import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';

TextStyle sheetStrong(BuildContext context, double size) => GoogleFonts.dmSans(
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: context.kColors.textPrimary,
);

TextStyle sheetMuted(BuildContext context, double size) => GoogleFonts.dmSans(
  fontSize: size,
  height: 1.4,
  color: context.kColors.textSecondary,
);

/// The frame all Profile edit sheets share: a title with a close button, the
/// content, Cancel and Save, and a note underneath.
class EditSheetFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onSave;
  final bool isSaving;
  final String saveLabel;
  final String? error;
  final String? footer;

  const EditSheetFrame({
    super.key,
    required this.title,
    required this.child,
    required this.onSave,
    this.isSaving = false,
    this.saveLabel = 'Save',
    this.error,
    this.footer = 'Saving updates your daily budget right away.',
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return AppSheet(
      color: colors.canvas,
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              IconButton.outlined(
                key: const ValueKey('edit-sheet-close'),
                tooltip: 'Close',
                onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: colors.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(
              error!,
              key: const ValueKey('edit-sheet-error'),
              style: sheetStrong(context, 13).copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  key: const ValueKey('edit-sheet-cancel'),
                  label: 'Cancel',
                  variant: PillButtonVariant.secondary,
                  onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PillButton(
                  key: const ValueKey('edit-sheet-save'),
                  label: saveLabel,
                  isLoading: isSaving,
                  onPressed: isSaving ? null : onSave,
                ),
              ),
            ],
          ),
          if (footer != null) ...[
            const SizedBox(height: 12),
            Text(
              footer!,
              textAlign: TextAlign.center,
              style: sheetMuted(context, 13),
            ),
          ],
        ],
      ),
    );
  }
}
