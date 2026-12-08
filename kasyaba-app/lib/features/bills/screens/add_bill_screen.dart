import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/bill_schedule.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/popup_form.dart';

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// ─────────────────────────────────────────────────────────────
///  Add New Bill Screen (Figma Node 42:6794)
/// ─────────────────────────────────────────────────────────────
class AddBillScreen extends ConsumerStatefulWidget {
  final String? initialName;

  const AddBillScreen({super.key, this.initialName});

  @override
  ConsumerState<AddBillScreen> createState() => _AddBillScreenState();
}

class _AddBillScreenState extends ConsumerState<AddBillScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  final _amountController = TextEditingController();

  /// Empty for a bill that does not end.
  final _paymentsController = TextEditingController();

  DateTime _dueDate = _dateOnly(DateTime.now().add(const Duration(days: 7)));
  String _repeats = 'Monthly'; // One of [_repeatOptions].
  String _remindMe = '1 day before';
  bool _isSubmitting = false;

  /// "Others" is chosen: the bill's name is typed instead of tapped.
  bool _others = false;

  static const List<String> _commonBills = [
    'Rent',
    'Electricity',
    'Water',
    'Internet',
    'Phone plan',
    'Tuition',
  ];

  static const List<String> _repeatOptions = [
    'Monthly',
    'Weekly',
    'Every 2 weeks',
    'Once',
  ];
  static const List<String> _remindOptions = [
    'On the day',
    '1 day before',
    '3 days before',
    '1 week before',
  ];
  static const Map<String, int> _remindLeadDays = {
    'On the day': 0,
    '1 day before': 1,
    '3 days before': 3,
    '1 week before': 7,
  };

  /// Five names to tap. The bills picked during setup come first, until each
  /// one has been added.
  List<String> _nameSuggestions() {
    final added = {
      for (final bill
          in ref.watch(billsProvider).valueOrNull ?? const <BillItem>[])
        bill.name.trim().toLowerCase(),
    };
    final picked = [
      for (final name
          in ref.watch(onboardingBillsProvider).valueOrNull ?? const <String>[])
        if (!added.contains(name.toLowerCase())) name,
    ];
    return [
      ...picked,
      ..._commonBills.where((name) => !picked.contains(name)),
    ].take(5).toList();
  }

  void _pickName(String name) {
    AppHaptics.selectionClick();
    setState(() {
      _others = false;
      _nameController.text = name;
    });
  }

  void _chooseOthers() {
    AppHaptics.selectionClick();
    setState(() {
      _others = true;
      // A tapped name is not carried into the typed one.
      if (_nameSuggestions().contains(_nameController.text.trim())) {
        _nameController.clear();
      }
    });
  }

  /// How the chosen repeat is sent to the server.
  String get _recurrence => switch (_repeats.toLowerCase()) {
    'once' => 'none',
    'weekly' => 'weekly',
    'every 2 weeks' => 'biweekly',
    _ => 'monthly',
  };

  int? get _payments {
    final count = int.tryParse(_paymentsController.text.trim());
    return _recurrence == 'none' || count == null || count < 1 ? null : count;
  }

  DateTime? get _lastPayment {
    final count = _payments;
    return count == null ? null : lastPaymentDate(_dueDate, _recurrence, count);
  }

  @override
  void initState() {
    super.initState();
    final initial = (widget.initialName ?? '').trim();
    _nameController = TextEditingController(text: initial);
    // A name that is not one of the common ones is shown in the Others box.
    _others = initial.isNotEmpty && !_commonBills.contains(initial);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _paymentsController.dispose();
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
        'Creating a bill needs an internet connection.',
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      KasyabaToast.showError(context, 'Please enter a bill name.');
      return;
    }

    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
        0.0;
    if (amount <= 0) {
      KasyabaToast.showError(context, 'Please enter a valid bill amount.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      AppHaptics.mediumImpact();
      final mutator = ref.read(transactionMutatorProvider);
      await mutator.addBill(
        name: name,
        amount: amount,
        startsOn: _dueDate,
        recurrence: _recurrence,
        endsOn: _lastPayment,
        reminderLeadDays: _remindLeadDays[_remindMe] ?? 1,
      );

      if (mounted) {
        KasyabaToast.showSuccess(
          context,
          'Bill reminder saved!',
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
            fallback: 'Could not save bill. Please try again.',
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

    final suggestions = _nameSuggestions();

    return KasyabaPopupForm(
      title: 'New bill',
      onClose: _handleClose,
      formKey: _formKey,
      children: [
        PopupAmountCard(
          fieldKey: const ValueKey('bill-amount'),
          controller: _amountController,
          inputFormatters: [currencyAmountInputFormatter],
          below: Text(
            'Bill amount',
            style: GoogleFonts.dmSans(
              fontSize: 13,
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 14),

        PopupQuickPicks(
          label: 'BILL',
          options: suggestions,
          controller: _nameController,
          othersOpen: _others,
          onPick: _pickName,
          onOthers: _chooseOthers,
          onTyped: (_) => setState(() {}),
          nameFieldKey: const ValueKey('bill-name'),
          nameLabel: 'Name',
          nameHint: 'e.g. Gym, Cable TV',
          maxLength: kMaxNameLength,
        ),
        const SizedBox(height: 14),

        // ── Due Date Card (Node 11:1530) ────────────────────────────
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pickDueDate,
          child: _buildInputRowCard(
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

        // ── REPEATS Section (Node 11:1535) ──────────────────────────
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'REPEATS',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: _repeatOptions.map((opt) {
                final isSelected = _repeats == opt;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    AppHaptics.selectionClick();
                    setState(() => _repeats = opt);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 17,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.primaryButton
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                      border: isSelected
                          ? null
                          : Border.all(
                              color: colors.icon.withValues(alpha: 0.4),
                              width: 1,
                            ),
                    ),
                    child: Text(
                      opt,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isSelected
                            ? colors.onPrimaryButton
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // A loan or installment ends after a number of payments; most bills
        // do not end.
        if (_recurrence != 'none') ...[
          PopupRowCard(
            label: 'Payments',
            child: TextField(
              key: const ValueKey('bill-payments'),
              controller: _paymentsController,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'No end',
                hintStyle: GoogleFonts.dmSans(
                  fontSize: 16,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
          if (_lastPayment != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Text(
                'Last payment: ${DateFormat('MMM d, yyyy').format(_lastPayment!)}.',
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  color: colors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 14),
        ],

        // ── REMIND ME Section (Node 11:1545) ────────────────────────
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'REMIND ME',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: _remindOptions.map((opt) {
                final isSelected = _remindMe == opt;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    AppHaptics.selectionClick();
                    setState(() => _remindMe = opt);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.primaryButton
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                      border: isSelected
                          ? null
                          : Border.all(
                              color: colors.icon.withValues(alpha: 0.4),
                              width: 1,
                            ),
                    ),
                    child: Text(
                      opt,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isSelected
                            ? colors.onPrimaryButton
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        const SizedBox(height: 14),

        const SizedBox(height: 10),

        if (!isOnline) ...[
          const NeedsInternetNotice(
            message:
                'Creating a bill needs an internet connection. Bills are generated on the server.',
          ),
          const SizedBox(height: 12),
        ],

        // ── CTA Button (Node 11:1570) ───────────────────────────────
        PillButton(
          label: 'Save bill',
          onPressed: _isSubmitting || !isOnline ? null : _handleSave,
          isLoading: _isSubmitting,
        ),
      ],
    );
  }

  Widget _buildInputRowCard({required String label, required Widget child}) =>
      PopupRowCard(label: label, child: child);
}
