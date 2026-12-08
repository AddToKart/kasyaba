import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../shared/widgets/app_sheet.dart';
import 'edit_sheet.dart';

/// "Edit: I am...". Returns the new answer when it was changed, so the caller
/// can ask about the salary or allowance again. Null when nothing changed.
Future<String?> showEditIncomeTypeSheet(
  BuildContext context, {
  required String? current,
}) {
  return showKasyabaSheet<String>(
    context: context,
    builder: (_) => _EditIncomeTypeSheet(current: current),
  );
}

class _EditIncomeTypeSheet extends ConsumerStatefulWidget {
  final String? current;

  const _EditIncomeTypeSheet({required this.current});

  @override
  ConsumerState<_EditIncomeTypeSheet> createState() =>
      _EditIncomeTypeSheetState();
}

class _EditIncomeTypeSheetState extends ConsumerState<_EditIncomeTypeSheet> {
  late String? _selected = widget.current;
  bool _saving = false;
  String? _error;

  static const _options = [
    ('salary', Icons.work_outline_rounded, 'Employee', 'I have a job and get a salary'),
    ('allowance', Icons.school_outlined, 'Student', 'I get an allowance'),
    ('other', Icons.person_outline_rounded, 'Prefer not to say', 'I get money on a regular schedule'),
  ];

  Future<void> _save() async {
    final selected = _selected;
    if (selected == null) return;
    if (selected == widget.current) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(transactionMutatorProvider).updateProfile(incomeType: selected);
      final userId = ref.read(authProvider).userId;
      if (userId != null) {
        await ref.read(onboardingProvider.notifier).saveIncomeType(userId, selected);
      }
      ref.invalidate(incomeTypeProvider);
      if (mounted) Navigator.of(context).pop(selected);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(
          error,
          fallback: 'Could not save. Check your connection.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return EditSheetFrame(
      title: 'Edit: I am...',
      isSaving: _saving,
      error: _error,
      onSave: _selected == null ? null : _save,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (value, icon, title, subtitle) in _options)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                button: true,
                selected: _selected == value,
                child: GestureDetector(
                  key: ValueKey('income-type-$value'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    AppHaptics.selectionClick();
                    setState(() => _selected = value);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _selected == value
                          ? colors.cardHero
                          : colors.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: _selected == value
                            ? colors.textPrimary
                            : colors.cardBorder,
                        width: _selected == value ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, color: colors.textPrimary),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: sheetStrong(context, 16)),
                              Text(subtitle, style: sheetMuted(context, 13)),
                            ],
                          ),
                        ),
                        Icon(
                          _selected == value
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: _selected == value
                              ? colors.textPrimary
                              : colors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 2),
          Text(
            'If you change this, we will ask about your salary or allowance again.',
            style: sheetMuted(context, 13),
          ),
        ],
      ),
    );
  }
}
