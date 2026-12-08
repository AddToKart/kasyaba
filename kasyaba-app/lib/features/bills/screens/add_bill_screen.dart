import 'dart:math' as math;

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
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/popup_form.dart';
import '../../transactions/widgets/category_picker_sheet.dart';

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
  String? _selectedCategoryId;
  String? _selectedCategoryName;
  bool _isSubmitting = false;

  static const List<String> _commonBills = [
    'Rent',
    'Electricity',
    'Water',
    'Internet',
    'Phone plan',
    'Tuition',
    'Car loan',
    'House loan',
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

  /// The bills picked during setup come first, until each one has been added.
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
    final others = _commonBills.where((name) => !picked.contains(name));
    final everyday = [
      ...picked,
      ...others.where((n) => !_isAmortization(n)),
    ].take(math.max(6, picked.length));
    // Loans are always offered, after the everyday bills.
    return [...everyday, ...others.where(_isAmortization)];
  }

  /// A loan: "Car loan", "House loan", or an older "... amortization" name.
  static bool _isAmortization(String name) {
    final lower = name.toLowerCase();
    return lower.contains('amortization') || lower.split(RegExp(r'[^a-z]+')).contains('loan');
  }

  /// Picking a loan's name also fills in the Amortization category.
  Future<void> _useName(String name) async {
    setState(() => _nameController.text = name);
    if (!_isAmortization(name) || _selectedCategoryId != null) return;

    final amortization = await findAmortizationCategory(ref);
    // The user may have typed or picked something else while it loaded.
    if (!mounted ||
        amortization == null ||
        _selectedCategoryId != null ||
        _nameController.text != name) {
      return;
    }
    setState(() {
      _selectedCategoryId = amortization.id;
      _selectedCategoryName = amortization.name;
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
    _nameController = TextEditingController(text: widget.initialName ?? '');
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

  Future<void> _showCategoryPicker() async {
    AppHaptics.selectionClick();
    final cached = ref.read(categoriesProvider).valueOrNull;
    List<Category> categories;
    if (cached != null && cached.isNotEmpty) {
      categories = cached;
    } else {
      try {
        categories = await ref.read(categoriesProvider.future);
      } catch (_) {
        categories = const [];
      }
    }
    if (!mounted) return;

    if (categories.isEmpty) {
      KasyabaToast.showInfo(
        context,
        'Categories unavailable',
        subtitle: 'You can still save this bill without a category.',
      );
      return;
    }

    final chosen = await showKasyabaSheet<Category>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;
        return AppSheet(
          color: colors.card,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Select Category',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  itemCount: categories.length + 1,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: colors.divider),
                  itemBuilder: (ctx, idx) {
                    if (idx == 0) {
                      final isSelected = _selectedCategoryId == null;
                      return ListTile(
                        title: Text(
                          'No category',
                          style: GoogleFonts.dmSans(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isSelected
                                ? colors.success
                                : colors.textPrimary,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_rounded,
                                color: colors.success,
                                size: 20,
                              )
                            : null,
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop(const Category(id: '', name: 'No category')),
                      );
                    }
                    final category = categories[idx - 1];
                    final isSelected = _selectedCategoryId == category.id;
                    return ListTile(
                      title: Text(
                        category.name,
                        style: GoogleFonts.dmSans(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: isSelected
                              ? colors.success
                              : colors.textPrimary,
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(
                              Icons.check_rounded,
                              color: colors.success,
                              size: 20,
                            )
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(category),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    if (chosen != null && mounted) {
      setState(() {
        _selectedCategoryId = chosen.id.isEmpty ? null : chosen.id;
        _selectedCategoryName = chosen.id.isEmpty ? null : chosen.name;
      });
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
        categoryId: _selectedCategoryId,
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
        // The amount, with the bill's name beneath it.
        PopupAmountCard(
          fieldKey: const ValueKey('bill-amount'),
          controller: _amountController,
          inputFormatters: [currencyAmountInputFormatter],
          below: PopupNameField(
            fieldKey: const ValueKey('bill-name'),
            controller: _nameController,
            hint: 'Bill name, e.g. Internet',
            maxLength: kMaxNameLength,
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 14),

        // One tap fills in a common bill name.
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final name in suggestions)
              CategoryChoicePill(
                label: name,
                isSelected: _nameController.text.trim() == name,
                onTap: () => _useName(name),
              ),
          ],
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
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Text(
              _lastPayment == null
                  ? 'For a loan or amortization, enter how many payments are left.'
                  : 'Last payment: ${DateFormat('MMM d, yyyy').format(_lastPayment!)}.',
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

        // ── Category Card (Node 11:1564) ────────────────────────────
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _showCategoryPicker,
          child: _buildInputRowCard(
            label: 'Category',
            child: Text(
              _selectedCategoryName ?? 'Select category',
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: _selectedCategoryName == null
                    ? colors.textSecondary
                    : colors.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),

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
