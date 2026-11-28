import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/offline/offline_capabilities.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/amount_keypad.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/category_resolver.dart';
import '../widgets/category_picker_sheet.dart';

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

bool _isFutureDate(DateTime date) =>
    _dateOnly(date).isAfter(_dateOnly(DateTime.now()));

String _categoryKey(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool _categoryNamesMatch(String left, String right) {
  final a = _categoryKey(left);
  final b = _categoryKey(right);
  return a == b || a.startsWith(b) || b.startsWith(a);
}

enum TransactionTypeMode { expense, income, transfer }

/// ─────────────────────────────────────────────────────────────
///  Add Transaction / Transfer Screen
///  Figma 1:1 Carbon Copy:
///    - Node 37:6387 (Add Expense)
///    - Node 37:6390 (Add Income)
///    - Node 42:6422 (Transfer Cash)
/// ─────────────────────────────────────────────────────────────
class AddTransactionScreen extends ConsumerStatefulWidget {
  final TransactionEntry? transaction;
  final String? initialType;

  const AddTransactionScreen({super.key, this.transaction, this.initialType});

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen> {
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _notesController = TextEditingController();
  final _feeController = TextEditingController(text: '');

  TransactionTypeMode _mode = TransactionTypeMode.expense;
  bool get _isExpense => _mode == TransactionTypeMode.expense;
  bool get _isIncome => _mode == TransactionTypeMode.income;
  bool get _isTransfer => _mode == TransactionTypeMode.transfer;

  bool _isSubmitting = false;
  String? _selectedCategory;
  String? _selectedCategoryName;
  String? _selectedAccount;
  String? _selectedToAccount;
  DateTime _selectedDate = _dateOnly(DateTime.now());
  String _selectedFeePreset = 'Free';
  String? _chosenIncomeSource;

  /// Starts on what this person actually receives. Only reads what is already
  /// loaded, so opening the sheet never waits for the network.
  String get _selectedIncomeSource {
    if (_chosenIncomeSource != null) return _chosenIncomeSource!;
    final saved = ref.exists(userProfileProvider)
        ? ref.read(userProfileProvider).valueOrNull?.incomeType
        : null;
    final remembered = ref.exists(incomeTypeProvider)
        ? ref.read(incomeTypeProvider).valueOrNull
        : null;
    return switch (saved ?? remembered) {
      'allowance' => 'Allowance',
      'other' => 'Other',
      _ => 'Salary',
    };
  }

  static const List<String> _incomeSources = [
    'Salary',
    'Freelance',
    'Allowance',
    'Other',
  ];

  static const List<Map<String, dynamic>> _transferFeePresets = [
    {'label': 'Free', 'amount': 0.0},
    {'label': '₱10', 'amount': 10.0},
    {'label': '₱15', 'amount': 15.0},
    {'label': '₱20', 'amount': 20.0},
  ];

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    if (transaction != null) {
      if (transaction.isTransfer) {
        _mode = TransactionTypeMode.transfer;
      } else if (transaction.isExpense) {
        _mode = TransactionTypeMode.expense;
      } else {
        _mode = TransactionTypeMode.income;
      }
    } else {
      final initial = widget.initialType?.toLowerCase();
      if (initial == 'income') {
        _mode = TransactionTypeMode.income;
      } else if (initial == 'transfer') {
        _mode = TransactionTypeMode.transfer;
      } else {
        _mode = TransactionTypeMode.expense;
      }
    }

    _selectedCategory = transaction?.categoryId ?? 'cat_food';
    _selectedCategoryName = transaction?.categoryName ?? 'Food & Dining';
    _selectedAccount = transaction?.accountId;
    _selectedDate = transaction?.date ?? _dateOnly(DateTime.now());

    if (transaction != null) {
      _amountController.text =
          transaction.amount == transaction.amount.roundToDouble()
          ? transaction.amount.toInt().toString()
          : transaction.amount.toStringAsFixed(2);
      _descriptionController.text = transaction.isUnnamed
          ? ''
          : transaction.title;
      _notesController.text = transaction.notes ?? '';
    }

    _amountController.addListener(_onStateChange);
    _descriptionController.addListener(_onStateChange);
    _feeController.addListener(_onStateChange);
  }

  String get _rawAmount => _amountController.text.replaceAll(',', '').trim();

  void _onStateChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _amountController.removeListener(_onStateChange);
    _descriptionController.removeListener(_onStateChange);
    _feeController.removeListener(_onStateChange);
    _amountController.dispose();
    _descriptionController.dispose();
    _feeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _handleClose() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/transactions');
    }
  }

  void _switchMode(TransactionTypeMode targetMode) {
    if (_mode == targetMode) return;
    AppHaptics.selectionClick();
    setState(() {
      _mode = targetMode;
    });
  }

  String _formatDateDisplay(DateTime date) {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    if (isToday) return 'Today';
    return DateFormat(date.year == now.year ? 'MMM d' : 'M/d/yy').format(date);
  }

  Future<void> _selectDate() async {
    AppHaptics.selectionClick();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      builder: (ctx, child) {
        if (child == null) return const SizedBox.shrink();
        return Theme(data: kasyabaDatePickerTheme(ctx), child: child);
      },
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = _dateOnly(picked));
    }
  }

  Future<void> _showAccountPicker({required bool isDestination}) async {
    AppHaptics.selectionClick();
    final accounts = ref.read(accountsProvider).valueOrNull ?? [];
    final balances = ref.read(accountBalancesProvider).valueOrNull ?? {};

    if (accounts.isEmpty) {
      KasyabaToast.showError(
        context,
        'No accounts available',
        subtitle: 'Create one in Accounts first.',
      );
      return;
    }

    await showKasyabaSheet<String>(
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
                  isDestination
                      ? 'Select Destination Account'
                      : 'Select Account',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  itemCount: accounts.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: colors.divider),
                  itemBuilder: (ctx, idx) {
                    final acc = accounts[idx];
                    final bal = balances[acc.id] ?? 0.0;
                    final isSelected = isDestination
                        ? _selectedToAccount == acc.id
                        : _selectedAccount == acc.id;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      title: Text(
                        acc.name,
                        style: GoogleFonts.dmSans(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: isSelected
                              ? colors.success
                              : colors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        acc.type.toUpperCase(),
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                      trailing: Text(
                        CurrencyFormatter.format(bal),
                        style: GoogleFonts.dmSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop(acc.id);
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    ).then((chosenId) {
      if (chosenId != null && mounted) {
        setState(() {
          if (isDestination) {
            _selectedToAccount = chosenId;
          } else {
            _selectedAccount = chosenId;
          }
        });
      }
    });
  }

  void _swapAccounts() {
    AppHaptics.mediumImpact();
    final accounts = ref.read(accountsProvider).valueOrNull ?? const <Account>[];
    final fromId = _effectiveAccountId(accounts);
    final toId = _effectiveToAccountId(accounts, fromId);

    // After swapping nulls, the effective-selection fallbacks would still
    // pick the same wallets (first account / its counterpart), making the
    // button look dead. Materialize the effective wallets as explicit
    // selections so the swap visibly flips the two rows.
    if (toId == null || toId == fromId) return;

    setState(() {
      _selectedAccount = toId;
      _selectedToAccount = fromId;
    });
  }

  String? _effectiveAccountId(List<Account> accounts) =>
      _selectedAccount ??
      widget.transaction?.accountId ??
      (accounts.isNotEmpty ? accounts.first.id : null);

  String? _effectiveToAccountId(List<Account> accounts, String? fromAccountId) {
    if (_selectedToAccount != null) return _selectedToAccount;
    if (accounts.length < 2) return null;
    return accounts
        .firstWhere(
          (account) => account.id != fromAccountId,
          orElse: () => accounts.last,
        )
        .id;
  }

  String get _incomeSourceValue {
    final description = _descriptionController.text.trim();
    return description.isNotEmpty ? description : _selectedIncomeSource;
  }

  Future<void> _handleSave() async {
    if (_isSubmitting) return;
    if (widget.transaction != null && !ref.read(isOnlineProvider)) {
      KasyabaToast.showInfo(
        context,
        'Editing a transaction needs an internet connection.',
      );
      return;
    }
    if ((double.tryParse(_rawAmount) ?? 0) <= 0) {
      KasyabaToast.showError(context, 'Enter an amount greater than zero.');
      return;
    }

    final accounts = ref.read(accountsProvider).valueOrNull ?? [];

    if (_isTransfer) {
      final fromAccountId = _effectiveAccountId(accounts);
      final toAccountId = _effectiveToAccountId(accounts, fromAccountId);
      if (fromAccountId == null ||
          !RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
          ).hasMatch(fromAccountId)) {
        KasyabaToast.showError(context, 'Select a valid source wallet.');
        return;
      }
      if (toAccountId == null ||
          !RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
          ).hasMatch(toAccountId)) {
        KasyabaToast.showError(context, 'Select a valid destination wallet.');
        return;
      }
      if (fromAccountId == toAccountId) {
        KasyabaToast.showError(
          context,
          'Source and destination wallets must be different.',
        );
        return;
      }

      final amount =
          double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
          0.0;
      if (amount <= 0) {
        KasyabaToast.showError(context, 'Enter an amount greater than zero.');
        return;
      }

      final fee =
          double.tryParse(_feeController.text.replaceAll(',', '').trim()) ??
          0.0;
      if (fee < 0) {
        KasyabaToast.showError(context, 'Transfer fee cannot be negative.');
        return;
      }

      setState(() => _isSubmitting = true);
      final description = _descriptionController.text.trim();
      final notes = _notesController.text.trim();

      try {
        final mutator = ref.read(transactionMutatorProvider);
        final fromAcc = accounts.firstWhere(
          (a) => a.id == fromAccountId,
          orElse: () => Account(id: fromAccountId, name: 'Source Wallet'),
        );
        final toAcc = accounts.firstWhere(
          (a) => a.id == toAccountId,
          orElse: () => Account(id: toAccountId, name: 'Destination Wallet'),
        );

        final transferNote = notes.isNotEmpty
            ? notes
            : (description.isNotEmpty
                  ? description
                  : 'Transfer: ${fromAcc.name} → ${toAcc.name}');

        final saveStatus = await mutator.addTransfer(
          fromAccountId: fromAccountId,
          toAccountId: toAccountId,
          amount: amount,
          transferredAt: _selectedDate,
          notes: transferNote,
        );

        if (fee > 0) {
          await mutator.addExpense(
            accountId: fromAccountId,
            categoryId: 'cat_other',
            categoryName: 'Bank & Transfer Fees',
            amount: fee,
            description: 'Transfer Fee (${fromAcc.name} → ${toAcc.name})',
            spentAt: _selectedDate,
            notes:
                'Automated transfer fee for transfer of ${CurrencyFormatter.format(amount)}',
          );
        }

        if (mounted) {
          final transferMsg = saveStatus == TransactionSaveStatus.queued
              ? 'Transfer saved offline'
              : 'Transfer recorded!';
          final transferSubtitle = saveStatus == TransactionSaveStatus.queued
              ? 'Will sync when online'
              : (fee > 0
                    ? '${CurrencyFormatter.format(amount)} + ${CurrencyFormatter.format(fee)} fee'
                    : CurrencyFormatter.format(amount));

          KasyabaToast.showSuccess(
            context,
            transferMsg,
            subtitle: transferSubtitle,
          );
          _handleClose();
        }
      } catch (e) {
        if (mounted) {
          KasyabaToast.showError(
            context,
            friendlyErrorMessage(
              e,
              fallback: 'Could not record transfer. Please try again.',
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
      return;
    }

    final accountId = _effectiveAccountId(accounts);
    if (accountId == null ||
        !RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
        ).hasMatch(accountId)) {
      KasyabaToast.showError(context, 'Select an available account first.');
      return;
    }

    var categoryIdToUse = _selectedCategory ?? 'cat_food';
    final serverCategories = ref.read(categoriesProvider).valueOrNull ?? [];
    final selectedCategoryName = _selectedCategoryName;
    final hasServerCategory = serverCategories.any(
      (category) => category.id == categoryIdToUse,
    );
    if (!hasServerCategory && selectedCategoryName != null) {
      for (final category in serverCategories) {
        if (_categoryNamesMatch(selectedCategoryName, category.name)) {
          categoryIdToUse = category.id;
          break;
        }
      }
    }

    final isExpense = _isExpense;
    setState(() => _isSubmitting = true);

    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
        0.0;
    final description = _descriptionController.text.trim();
    final notes = _notesController.text.trim();
    final incomeSource = _incomeSourceValue;
    final isScheduled = _isFutureDate(_selectedDate);

    try {
      final mutator = ref.read(transactionMutatorProvider);
      TransactionSaveStatus? saveStatus;
      final existing = widget.transaction;
      if (existing != null) {
        if (isExpense) {
          if (!isCategoryUuid(categoryIdToUse)) {
            categoryIdToUse = await resolveCategoryId(
              dio: ref.read(dioProvider),
              categoryId: categoryIdToUse,
              categoryName: _selectedCategoryName,
            );
          }
          await mutator.updateExpense(
            id: existing.id,
            accountId: accountId,
            categoryId: categoryIdToUse,
            amount: amount,
            description: description.isNotEmpty ? description : 'Expense',
            spentAt: _selectedDate,
            notes: notes,
          );
        } else {
          await mutator.updateIncome(
            id: existing.id,
            accountId: accountId,
            amount: amount,
            source: incomeSource,
            receivedAt: _selectedDate,
            notes: notes,
          );
        }
      } else if (isExpense) {
        saveStatus = await mutator.addExpense(
          accountId: accountId,
          categoryId: categoryIdToUse,
          categoryName: _selectedCategoryName,
          amount: amount,
          description: description.isNotEmpty ? description : 'Expense',
          spentAt: _selectedDate,
          notes: notes,
        );
      } else {
        saveStatus = await mutator.addIncome(
          accountId: accountId,
          amount: amount,
          source: incomeSource,
          receivedAt: _selectedDate,
          notes: notes,
        );
      }

      if (mounted) {
        final label = isExpense ? 'Expense' : 'Income';
        final message = saveStatus == TransactionSaveStatus.queued
            ? '$label saved offline'
            : existing != null
            ? '$label updated'
            : isScheduled
            ? '$label scheduled'
            : '$label recorded!';
        final subtitle = saveStatus == TransactionSaveStatus.queued
            ? 'Will sync automatically when online'
            : CurrencyFormatter.format(amount);

        if (isExpense) {
          KasyabaToast.showInfo(
            context,
            message,
            subtitle: subtitle,
            icon: Icons.receipt_long_rounded,
            accentColor: context.kColors.danger,
          );
        } else {
          KasyabaToast.showSuccess(context, message, subtitle: subtitle);
        }
        _handleClose();
      }
    } catch (e) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(
            e,
            fallback:
                'Could not save ${isExpense ? "expense" : "income"}. Please try again.',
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
    final isEditing = widget.transaction != null;
    final queueableAction = switch (_mode) {
      TransactionTypeMode.expense => OfflineAction.addExpense,
      TransactionTypeMode.income => OfflineAction.addIncome,
      TransactionTypeMode.transfer => OfflineAction.addTransfer,
    };
    final accounts = ref.watch(accountsProvider).valueOrNull ?? [];
    final balances = ref.watch(accountBalancesProvider).valueOrNull ?? {};

    final effectiveAccountId = _effectiveAccountId(accounts);
    final effectiveToAccountId = _effectiveToAccountId(
      accounts,
      effectiveAccountId,
    );

    final currentAccount = accounts
        .where((account) => account.id == effectiveAccountId)
        .firstOrNull;
    final currentToAccount = accounts
        .where((account) => account.id == effectiveToAccountId)
        .firstOrNull;

    final currentAccountBalance = currentAccount == null
        ? 0.0
        : balances[currentAccount.id] ?? 0.0;

    final displayAccount = currentAccount ?? const Account(id: '', name: '—');
    final displayToAccount =
        currentToAccount ?? const Account(id: '', name: '—');

    final fetchedCategories = ref.watch(categoriesProvider).valueOrNull;
    final categories = (fetchedCategories == null || fetchedCategories.isEmpty)
        ? defaultCategoriesList
        : fetchedCategories;

    final inputAmount = double.tryParse(_rawAmount) ?? 0.0;
    // When editing, the balance already includes the saved entry, so its old
    // effect is taken out before the new amount is applied.
    final saved = widget.transaction;
    var savedEffect = 0.0;
    if (saved != null &&
        saved.status == 'posted' &&
        saved.accountId == effectiveAccountId) {
      savedEffect = saved.type == 'income' ? saved.amount : -saved.amount;
    }
    // A new transfer's fee also leaves the source wallet.
    final previewFee = _isTransfer && !isEditing
        ? math.max(0.0, double.tryParse(_feeController.text.trim()) ?? 0.0)
        : 0.0;
    final change = _isIncome ? inputAmount : -(inputAmount + previewFee);
    final afterBalance = currentAccountBalance - savedEffect + change;
    final goesBelowZero =
        !_isIncome &&
        accounts.isNotEmpty &&
        inputAmount > 0 &&
        afterBalance < -0.005;

    final String buttonLabel;
    if (isEditing) {
      buttonLabel =
          'Update ${_isExpense ? "expense" : (_isIncome ? "income" : "transfer")}';
    } else {
      buttonLabel = _isExpense
          ? 'Save expense'
          : (_isIncome ? 'Save income' : 'Save transfer');
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // The dimmed area above the sheet closes it.
            Expanded(
              child: Semantics(
                button: true,
                label: 'Close',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _handleClose,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height -
                    MediaQuery.paddingOf(context).top -
                    24,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(32),
                  ),
                  border: Border(
                    top: BorderSide(color: colors.cardBorderStrong),
                  ),
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHandle(),
                      if (isEditing) ...[
                        Text(
                          _isExpense
                              ? 'Edit Expense'
                              : (_isIncome ? 'Edit Income' : 'Edit Transfer'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      SlidingSegmentedPill(
                        height: 48,
                        pillRadius: 22,
                        borderRadius: 28,
                        fontSize: 14,
                        backgroundColor: colors.canvas,
                        items: const ['Expense', 'Income', 'Transfer'],
                        selectedIndex: _mode.index,
                        onChanged: (idx) =>
                            _switchMode(TransactionTypeMode.values[idx]),
                      ),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '₱ ${formatAmountInput(_rawAmount)}',
                          key: const ValueKey('transaction-amount'),
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 42,
                            fontWeight: FontWeight.bold,
                            color: _rawAmount.isEmpty
                                ? colors.textSecondary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                      // Balance preview, hidden until a real wallet exists so
                      // it never shows fabricated values.
                      Text(
                        accounts.isEmpty
                            ? 'Add a wallet to track its balance live'
                            : '${_isTransfer ? '${displayAccount.name}:' : 'Balance after:'} '
                                  '${CurrencyFormatter.format(currentAccountBalance)} → '
                                  '${CurrencyFormatter.format(afterBalance)}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                      // Allowed, because records can lag behind real money, but
                      // never silently.
                      if (goesBelowZero)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'This is more than ${displayAccount.name} has.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.dmSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.danger,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      if (_isExpense)
                        ..._buildCategorySection(categories)
                      else if (_isIncome)
                        ..._buildSourceSection()
                      else
                        ..._buildTransferSection(
                          displayAccount,
                          displayToAccount,
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (!_isTransfer) ...[
                            Expanded(
                              child: _buildDetailPill(
                                icon: Icons.account_balance_wallet_outlined,
                                label: displayAccount.name,
                                onTap: () =>
                                    _showAccountPicker(isDestination: false),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: _buildDetailPill(
                              icon: Icons.calendar_today_outlined,
                              label: _formatDateDisplay(_selectedDate),
                              onTap: _selectDate,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildDetailPill(
                              icon: Icons.edit_outlined,
                              label: _hasNote ? 'Edit note' : 'Add note',
                              onTap: _showNoteSheet,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AmountKeypad(
                        keyColor: colors.canvas,
                        onKey: (key) => _amountController.text =
                            applyAmountKey(_rawAmount, key),
                      ),
                      if (!isOnline) ...[
                        if (isEditing)
                          const NeedsInternetNotice(
                            message:
                                'Editing a transaction needs an internet connection.',
                          )
                        else if (OfflineCapabilities.isQueueable(
                          queueableAction,
                        ))
                          const OfflineQueuedNote(),
                        const SizedBox(height: 10),
                      ],
                      PillButton(
                        label: buttonLabel,
                        height: 52,
                        onPressed: _isSubmitting || (isEditing && !isOnline)
                            ? null
                            : _handleSave,
                        isLoading: _isSubmitting,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHandle() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragEnd: (details) {
      if ((details.primaryVelocity ?? 0) > 200) _handleClose();
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          width: 44,
          height: 5,
          decoration: BoxDecoration(
            color: context.kColors.icon.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    ),
  );

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.0,
        color: context.kColors.textSecondary,
      ),
    ),
  );

  /// The selected category first, then two others, then the full picker.
  List<Widget> _buildCategorySection(List<Category> categories) {
    final selectedName = _selectedCategoryName ?? categories.first.name;
    final quick = <String, String>{};
    final selected = categories.where(
      (c) => c.id == _selectedCategory || c.name == selectedName,
    );
    if (selected.isEmpty) {
      quick[selectedName] = _selectedCategory ?? categories.first.id;
    } else {
      quick[selected.first.name] = selected.first.id;
    }
    for (final category in categories) {
      if (quick.length >= 3) break;
      final isSame = selected.isEmpty
          ? _categoryNamesMatch(category.name, selectedName)
          : category.id == selected.first.id;
      if (!isSame) quick[category.name] = category.id;
    }

    return [
      _sectionLabel('CATEGORY'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (index, entry) in quick.entries.indexed)
            CategoryChoicePill(
              label: entry.key,
              isSelected: index == 0,
              onTap: () => _selectCategory(entry.value, entry.key),
            ),
          CategoryChoicePill(
            label: 'More',
            isSelected: false,
            onTap: () async {
              final picked = await showCategoryPickerSheet(
                context,
                selectedName: selectedName,
              );
              if (picked != null && mounted) {
                _selectCategory(picked.id, picked.name);
              }
            },
          ),
        ],
      ),
    ];
  }

  void _selectCategory(String id, String name) {
    AppHaptics.selectionClick();
    setState(() {
      _selectedCategory = id;
      _selectedCategoryName = name;
    });
  }

  List<Widget> _buildSourceSection() => [
    _sectionLabel('SOURCE'),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final source in _incomeSources)
          CategoryChoicePill(
            label: source,
            isSelected: _selectedIncomeSource == source,
            onTap: () {
              AppHaptics.selectionClick();
              final current = _descriptionController.text.trim();
              final isPreset =
                  current.isEmpty || _incomeSources.contains(current);
              setState(() {
                _chosenIncomeSource = source;
                if (isPreset) _descriptionController.text = source;
              });
            },
          ),
      ],
    ),
  ];

  List<Widget> _buildTransferSection(Account from, Account to) {
    final colors = context.kColors;

    Widget wallet(String label, Account account, bool isDestination) {
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showAccountPicker(isDestination: isDestination),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: colors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final customFee = !_transferFeePresets.any(
      (preset) => preset['label'] == _selectedFeePreset,
    );

    return [
      Row(
        children: [
          wallet('From', from, false),
          IconButton(
            tooltip: 'Swap',
            onPressed: _swapAccounts,
            icon: ColorFiltered(
              colorFilter: ColorFilter.mode(colors.icon, BlendMode.srcIn),
              child: SvgPicture.asset(
                'assets/images/transfer_swap.svg',
                width: 20,
                height: 20,
              ),
            ),
          ),
          wallet('To', to, true),
        ],
      ),
      const SizedBox(height: 10),
      _sectionLabel('TRANSFER FEE'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final preset in _transferFeePresets)
            CategoryChoicePill(
              label: preset['label'] as String,
              isSelected: _selectedFeePreset == preset['label'],
              onTap: () {
                AppHaptics.selectionClick();
                final fee = preset['amount'] as double;
                setState(() {
                  _selectedFeePreset = preset['label'] as String;
                  _feeController.text = fee > 0 ? fee.toStringAsFixed(2) : '';
                });
              },
            ),
          CategoryChoicePill(
            label: customFee
                ? CurrencyFormatter.format(
                    double.tryParse(_feeController.text) ?? 0,
                  )
                : 'Other',
            isSelected: customFee,
            onTap: _showCustomFeeSheet,
          ),
        ],
      ),
    ];
  }

  Widget _buildDetailPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final colors = context.kColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: colors.textPrimary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _hasNote {
    if (_notesController.text.trim().isNotEmpty) return true;
    final title = _descriptionController.text.trim();
    return title.isNotEmpty && !_incomeSources.contains(title);
  }

  /// Expenses and income keep a title and optional notes; transfers a note.
  Future<void> _showNoteSheet() {
    return _showTextSheet(
      title: 'Add note',
      fields: [
        if (!_isTransfer)
          _SheetField(
            controller: _descriptionController,
            label: 'Name (optional)',
            hint: _isExpense ? 'e.g. Movie night' : 'e.g. Salary payout',
            maxLength: kMaxDescriptionLength,
          ),
        _SheetField(
          controller: _notesController,
          label: _isTransfer ? 'Note' : 'More details',
          hint: 'Optional',
          maxLength: kMaxNotesLength,
        ),
      ],
    );
  }

  Future<void> _showCustomFeeSheet() async {
    await _showTextSheet(
      title: 'Transfer fee',
      fields: [
        _SheetField(
          controller: _feeController,
          label: 'Fee in pesos',
          hint: '0.00',
          isAmount: true,
        ),
      ],
    );
    if (!mounted) return;
    final fee = double.tryParse(_feeController.text.trim()) ?? 0;
    final preset = _transferFeePresets.where((p) => p['amount'] == fee);
    setState(() {
      _selectedFeePreset = preset.isEmpty
          ? 'Other'
          : preset.first['label'] as String;
    });
  }

  Future<void> _showTextSheet({
    required String title,
    required List<_SheetField> fields,
  }) {
    return showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;
        return AppSheet(
          color: colors.card,
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
              for (final field in fields) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: field.controller,
                  maxLength: field.maxLength,
                  inputFormatters: field.isAmount
                      ? [currencyAmountInputFormatter]
                      : null,
                  keyboardType: field.isAmount
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  style: GoogleFonts.dmSans(color: colors.textPrimary),
                  decoration: InputDecoration(
                    labelText: field.label,
                    hintText: field.hint,
                    counterText: '',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              PillButton(
                label: 'Done',
                onPressed: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SheetField {
  final TextEditingController controller;
  final String label;
  final String hint;
  final int? maxLength;
  final bool isAmount;

  const _SheetField({
    required this.controller,
    required this.label,
    required this.hint,
    this.maxLength,
    this.isAmount = false,
  });
}
