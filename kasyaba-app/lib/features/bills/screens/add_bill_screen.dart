import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/popup_form.dart';

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// Add Reminder: a bill's name and the day it is due. A reminder holds no
/// amount and moves no money; what was paid is recorded in Activity.
class AddBillScreen extends ConsumerStatefulWidget {
  final String? initialName;

  const AddBillScreen({super.key, this.initialName});

  @override
  ConsumerState<AddBillScreen> createState() => _AddBillScreenState();
}

class _AddBillScreenState extends ConsumerState<AddBillScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;

  DateTime _dueDate = _dateOnly(DateTime.now().add(const Duration(days: 7)));
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: (widget.initialName ?? '').trim(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _handleClose() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/bills');
    }
  }

  Future<void> _pickDueDate() async {
    AppHaptics.selectionClick();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      builder: (ctx, child) {
        if (child == null) return const SizedBox.shrink();
        return Theme(data: kasyabaDatePickerTheme(ctx), child: child);
      },
    );
    if (picked != null && mounted) {
      setState(() => _dueDate = _dateOnly(picked));
    }
  }

  Future<void> _handleSave() async {
    if (_isSubmitting) return;
    if (!ref.read(isOnlineProvider)) {
      KasyabaToast.showInfo(
        context,
        'Adding a reminder needs an internet connection.',
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      KasyabaToast.showError(context, 'Please enter a bill name.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      AppHaptics.mediumImpact();
      await ref
          .read(transactionMutatorProvider)
          .addBill(name: name, startsOn: _dueDate, recurrence: 'once');

      if (mounted) {
        KasyabaToast.showSuccess(
          context,
          'Reminder saved!',
          subtitle: '$name due ${DateFormat('MMM d').format(_dueDate)}',
        );
        _handleClose();
      }
    } catch (e) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(
            e,
            fallback: 'Could not save the reminder. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isOnline = ref.watch(isOnlineProvider);

    return KasyabaPopupForm(
      title: 'New reminder',
      onClose: _handleClose,
      formKey: _formKey,
      children: [
        PopupRowCard(
          label: 'Bill name',
          child: TextField(
            key: const ValueKey('bill-name'),
            controller: _nameController,
            maxLength: kMaxNameLength,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            style: GoogleFonts.dmSans(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: 'e.g. Electricity',
              hintStyle: GoogleFonts.dmSans(
                fontSize: 16,
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        GestureDetector(
          key: const ValueKey('bill-due-date'),
          behavior: HitTestBehavior.opaque,
          onTap: _pickDueDate,
          child: PopupRowCard(
            label: 'Due date',
            child: Text(
              DateFormat(
                _dueDate.year == DateTime.now().year
                    ? 'EEE, MMM d'
                    : 'MMM d, yyyy',
              ).format(_dueDate),
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'A reminder does not take money by itself. When you mark it as '
            'paid, you type how much you paid and which part it came from.',
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(
              fontSize: 13,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (!isOnline) ...[
          const NeedsInternetNotice(
            message:
                'Adding a reminder needs an internet connection. Reminders are '
                'kept on the server.',
          ),
          const SizedBox(height: 12),
        ],
        PillButton(
          label: 'Save reminder',
          onPressed: _isSubmitting || !isOnline ? null : _handleSave,
          isLoading: _isSubmitting,
        ),
      ],
    );
  }
}
