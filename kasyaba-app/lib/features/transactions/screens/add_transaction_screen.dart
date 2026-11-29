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
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/category_resolver.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/wallet_picker_sheet.dart';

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

final _walletIdPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

/// A saved wallet, or one that will be created when this entry is saved.
bool _isUsableWallet(String? id) =>
    id != null &&
    (_walletIdPattern.hasMatch(id) || parseNewWalletChoice(id) != null);

/// The categories shown as tiles, in this order, when the account has them.
const List<String> _tileOrder = [
  'food',
  'transport',
  'utilities',
  'rent',
  'shopping',
  'education',
  'health',
];

const int _categoryTileCount = 7;

/// Up to seven categories in a fixed order. The selected one is always among
/// them.
List<Category> _tileCategories(List<Category> all, Category selected) {
  final tiles = <Category>[];
  bool isFree(Category c) => !tiles.any((t) => t.id == c.id);

  for (final wanted in _tileOrder) {
    final free = all.where(isFree);
    final match =
        free.where((c) => _categoryKey(c.name) == wanted).firstOrNull ??
        free.where((c) => _categoryKey(c.name).startsWith(wanted)).firstOrNull;
    if (match != null) tiles.add(match);
  }
  for (final category in all) {
    if (tiles.length >= _categoryTileCount) break;
    if (isFree(category)) tiles.add(category);
  }
  if (isFree(selected)) {
    if (tiles.length >= _categoryTileCount) tiles.removeLast();
    tiles.add(selected);
  }
  return tiles;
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
  final _customSourceController = TextEditingController();

  /// The income type the user typed after choosing "Other".
  String _customSource = '';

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
    // The server's own name for this category, so it is not shown twice.
    _selectedCategoryName = transaction?.categoryName ?? 'Food';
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
      final title = _descriptionController.text.trim();
      if (_mode == TransactionTypeMode.income &&
          title.isNotEmpty &&
          !_incomeSources.contains(title)) {
        _chosenIncomeSource = 'Other';
        _customSource = title;
      }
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
    _customSourceController.dispose();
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
    // A name filled in by an income source must not follow into an expense.
    if (_isIncome && _isFilledBySource(_descriptionController.text.trim())) {
      _descriptionController.clear();
    }
    setState(() {
      _mode = targetMode;
    });
  }

  bool _isFilledBySource(String name) =>
      _incomeSources.contains(name) ||
      (_customSource.isNotEmpty && name == _customSource);

  /// Closes the phone keyboard before opening a menu or another sheet, so it
  /// does not cover it or jump back afterwards.
  Future<void> _hideKeyboard() async {
    final isOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusManager.instance.primaryFocus?.unfocus();
    if (isOpen) await Future<void>.delayed(const Duration(milliseconds: 300));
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
    await _hideKeyboard();
    if (!mounted) return;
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

  Future<void> _pickDestination() async {
    AppHaptics.selectionClick();
    await _hideKeyboard();
    if (!mounted) return;
    final accounts = ref.read(accountsProvider).valueOrNull ?? const <Account>[];
    final fromId = _effectiveAccountId(accounts);
    final chosen = await showTransferDestinationSheet(
      context,
      accounts: accounts,
      from: _walletById(fromId, accounts),
      selectedId: _effectiveToAccountId(accounts, fromId),
    );
    if (chosen != null && mounted) {
      setState(() => _selectedToAccount = chosen.id);
    }
  }

  /// A saved wallet, or the one that would be created for this id.
  Account? _walletById(String? id, List<Account> accounts) {
    if (id == null) return null;
    return accounts.where((account) => account.id == id).firstOrNull ??
        parseNewWalletChoice(id);
  }

  /// The server id of a picked wallet. One that does not exist yet is created
  /// here, so nothing is added until something is really saved to it.
  Future<String> _resolveWallet(String id) async {
    final choice = parseNewWalletChoice(id);
    if (choice == null) return id;

    // Look first, so a retry never creates the same wallet twice.
    final existing = await _findWalletId(choice.name);
    if (existing != null) return existing;
    final created = await ref
        .read(transactionMutatorProvider)
        .createAccount(name: choice.name, type: choice.type);
    final resolved = created ?? await _findWalletId(choice.name);
    if (resolved == null) {
      throw StateError('The server did not return the new wallet.');
    }
    return resolved;
  }

  Future<String?> _findWalletId(String name) async {
    final response = await ref.read(dioProvider).get('/accounts');
    for (final raw in response.data['data'] as List<dynamic>? ?? const []) {
      final wallet = raw as Map<String, dynamic>;
      if (wallet['name']?.toString().toLowerCase() == name.toLowerCase()) {
        return wallet['id']?.toString();
      }
    }
    return null;
  }

  /// A wallet can only be created online. Explains that and returns false.
  bool _canCreateWallets(List<String> ids) {
    if (ref.read(isOnlineProvider)) return true;
    final missing = ids.map(parseNewWalletChoice).nonNulls.firstOrNull;
    if (missing == null) return true;
    KasyabaToast.showInfo(
      context,
      'Connect to the internet to use ${missing.name} the first time.',
    );
    return false;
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
    if (description.isNotEmpty) return description;
    final source = _selectedIncomeSource;
    return source == 'Other' && _customSource.isNotEmpty
        ? _customSource
        : source;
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
      final fromChoice = _effectiveAccountId(accounts);
      final toChoice = _effectiveToAccountId(accounts, fromChoice);
      if (!_isUsableWallet(fromChoice)) {
        KasyabaToast.showError(context, 'Select a valid source wallet.');
        return;
      }
      if (!_isUsableWallet(toChoice)) {
        KasyabaToast.showError(context, 'Select a valid destination wallet.');
        return;
      }
      if (fromChoice == toChoice) {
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

      if (!_canCreateWallets([fromChoice!, toChoice!])) return;

      setState(() => _isSubmitting = true);
      final description = _descriptionController.text.trim();
      final notes = _notesController.text.trim();
      final fromAcc =
          _walletById(fromChoice, accounts) ??
          Account(id: fromChoice, name: 'Source Wallet');
      final toAcc =
          _walletById(toChoice, accounts) ??
          Account(id: toChoice, name: 'Destination Wallet');

      try {
        final mutator = ref.read(transactionMutatorProvider);
        final fromAccountId = await _resolveWallet(fromChoice);
        final toAccountId = await _resolveWallet(toChoice);
        if (mounted) {
          setState(() {
            _selectedAccount = fromAccountId;
            _selectedToAccount = toAccountId;
          });
        }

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

    final walletChoice = _effectiveAccountId(accounts);
    if (!_isUsableWallet(walletChoice)) {
      KasyabaToast.showError(context, 'Select an available account first.');
      return;
    }
    if (!_canCreateWallets([walletChoice!])) return;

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
      final accountId = await _resolveWallet(walletChoice);
      if (mounted) setState(() => _selectedAccount = accountId);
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
    final loadedAccounts = ref.watch(accountsProvider).valueOrNull;
    final accounts = loadedAccounts ?? const <Account>[];
    final balances = ref.watch(accountBalancesProvider).valueOrNull ?? {};

    final effectiveAccountId = _effectiveAccountId(accounts);
    final effectiveToAccountId = _effectiveToAccountId(
      accounts,
      effectiveAccountId,
    );

    final currentAccount = _walletById(effectiveAccountId, accounts);
    final currentToAccount = _walletById(effectiveToAccountId, accounts);
    // Offered only once the wallets are known, so none is suggested twice.
    final choices = loadedAccounts == null
        ? const <Account>[]
        : walletChoices(loadedAccounts);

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
        currentAccount != null &&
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
      body: SafeArea(
        bottom: false,
        // Measured inside the scaffold, so the sheet also fits the space left
        // above the phone keyboard.
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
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
                  maxHeight: constraints.maxHeight > 24
                      ? constraints.maxHeight - 24
                      : constraints.maxHeight,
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHandle(),
                              if (isEditing) ...[
                                Text(
                                  _isExpense
                                      ? 'Edit Expense'
                                      : (_isIncome
                                            ? 'Edit Income'
                                            : 'Edit Transfer'),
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
                                onChanged: (idx) => _switchMode(
                                  TransactionTypeMode.values[idx],
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildAmountField(autofocus: !isEditing),
                              // Balance preview, hidden until a real wallet
                              // exists so it never shows fabricated values.
                              Text(
                                currentAccount == null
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
                              // Allowed, because records can lag behind real
                              // money, but never silently.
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
                                  choices,
                                  balances,
                                ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  if (!_isTransfer) ...[
                                    Expanded(
                                      flex: 4,
                                      child: _walletMenu(
                                        choices: choices,
                                        balances: balances,
                                        selectedId: displayAccount.id,
                                        onSelected: (id) => setState(
                                          () => _selectedAccount = id,
                                        ),
                                        builder: (open) => _buildDetailPill(
                                          icon:
                                              Icons.keyboard_arrow_down_rounded,
                                          iconAfterLabel: true,
                                          label: displayAccount.name,
                                          onTap: open,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    flex: 3,
                                    child: _buildDetailPill(
                                      icon: Icons.calendar_today_outlined,
                                      label: _formatDateDisplay(_selectedDate),
                                      onTap: _selectDate,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 3,
                                    child: _buildDetailPill(
                                      icon: Icons.edit_outlined,
                                      label: _hasNote
                                          ? 'Edit note'
                                          : 'Add note',
                                      onTap: _showNoteSheet,
                                    ),
                                  ),
                                ],
                              ),
                              if (!isOnline) ...[
                                const SizedBox(height: 10),
                                if (isEditing)
                                  const NeedsInternetNotice(
                                    message:
                                        'Editing a transaction needs an internet connection.',
                                  )
                                else if (OfflineCapabilities.isQueueable(
                                  queueableAction,
                                ))
                                  const OfflineQueuedNote(),
                              ],
                            ],
                          ),
                        ),
                      ),
                      // Stays in view while the rest scrolls.
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          12,
                          20,
                          12 + MediaQuery.paddingOf(context).bottom,
                        ),
                        child: PillButton(
                          label: buttonLabel,
                          height: 52,
                          onPressed: _isSubmitting || (isEditing && !isOnline)
                              ? null
                              : _handleSave,
                          isLoading: _isSubmitting,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Typed with the phone's own number keyboard.
  Widget _buildAmountField({required bool autofocus}) {
    final colors = context.kColors;
    final style = GoogleFonts.bricolageGrotesque(
      fontSize: 42,
      fontWeight: FontWeight.bold,
      color: colors.textPrimary,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '₱',
          style: style.copyWith(
            color: _rawAmount.isEmpty ? colors.textSecondary : null,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: IntrinsicWidth(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 96),
              child: TextField(
                key: const ValueKey('transaction-amount'),
                controller: _amountController,
                autofocus: autofocus,
                inputFormatters: [currencyAmountInputFormatter],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                style: style,
                cursorColor: colors.textPrimary,
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  hintText: '0',
                  hintStyle: style.copyWith(color: colors.textSecondary),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// A dropdown of wallets and their balances, opened by [builder]'s button.
  Widget _walletMenu({
    required List<Account> choices,
    required Map<String, double> balances,
    required String selectedId,
    required ValueChanged<String> onSelected,
    required Widget Function(VoidCallback open) builder,
  }) {
    final colors = context.kColors;
    TextStyle style(Color color, FontWeight weight) =>
        GoogleFonts.dmSans(fontSize: 14, fontWeight: weight, color: color);

    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 6),
        ),
        maximumSize: const WidgetStatePropertyAll(Size(320, 300)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: colors.cardBorderStrong),
          ),
        ),
      ),
      menuChildren: [
        for (final wallet in choices)
          MenuItemButton(
            key: ValueKey('wallet-option-${wallet.id}'),
            leadingIcon: Icon(
              walletIcon(wallet.type),
              size: 20,
              color: colors.textPrimary,
            ),
            trailingIcon: Icon(
              Icons.check_rounded,
              size: 18,
              color: wallet.id == selectedId
                  ? colors.success
                  : Colors.transparent,
            ),
            onPressed: () {
              AppHaptics.selectionClick();
              onSelected(wallet.id);
            },
            child: SizedBox(
              width: 190,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      wallet.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style(colors.textPrimary, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(balances[wallet.id] ?? 0),
                    style: style(colors.textSecondary, FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
      ],
      builder: (_, menu, _) => builder(() => _toggleWalletMenu(menu, choices)),
    );
  }

  Future<void> _toggleWalletMenu(
    MenuController menu,
    List<Account> choices,
  ) async {
    if (menu.isOpen) {
      menu.close();
      return;
    }
    AppHaptics.selectionClick();
    if (choices.isEmpty) {
      KasyabaToast.showError(
        context,
        'Your wallets are not loaded yet',
        subtitle: 'Check your connection and try again.',
      );
      return;
    }
    await _hideKeyboard();
    if (mounted) menu.open();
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

  /// The category that will be saved, matched by id first and then by name.
  Category _selectedFrom(List<Category> categories) {
    final name = _selectedCategoryName ?? categories.first.name;
    return categories.where((c) => c.id == _selectedCategory).firstOrNull ??
        categories
            .where((c) => _categoryKey(c.name) == _categoryKey(name))
            .firstOrNull ??
        categories
            .where((c) => _categoryNamesMatch(c.name, name))
            .firstOrNull ??
        // A category that is not in the list, such as an archived one.
        Category(id: _selectedCategory ?? categories.first.id, name: name);
  }

  /// Two even rows of category tiles, ending with "More".
  List<Widget> _buildCategorySection(List<Category> categories) {
    final selected = _selectedFrom(categories);
    final tiles = <Widget>[
      for (final category in _tileCategories(categories, selected))
        _categoryTile(
          key: ValueKey('category-tile-${category.name}'),
          label: category.name == 'Transportation'
              ? 'Transport'
              : category.name,
          icon: CategoryIconHelper.getIcon(category.name),
          isSelected: category.id == selected.id,
          onTap: () => _selectCategory(category.id, category.name),
        ),
      _categoryTile(
        key: const ValueKey('category-tile-more'),
        label: 'More',
        icon: Icons.grid_view_rounded,
        isSelected: false,
        onTap: () async {
          await _hideKeyboard();
          if (!mounted) return;
          final picked = await showCategoryPickerSheet(
            context,
            selectedName: selected.name,
          );
          if (picked != null && mounted) {
            _selectCategory(picked.id, picked.name);
          }
        },
      ),
    ];

    return [
      _sectionLabel('CATEGORY'),
      for (var start = 0; start < tiles.length; start += 4) ...[
        if (start > 0) const SizedBox(height: 8),
        Row(
          children: [
            for (var i = start; i < start + 4; i++) ...[
              if (i > start) const SizedBox(width: 8),
              Expanded(
                child: i < tiles.length ? tiles[i] : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ],
    ];
  }

  Widget _categoryTile({
    required Key key,
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colors = context.kColors;
    final foreground = isSelected ? colors.onPrimaryButton : colors.textPrimary;
    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected ? colors.primaryButton : colors.canvas,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected ? colors.primaryButton : colors.cardBorder,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
            // "Other" shows what the user typed for it.
            label: source == 'Other' && _customSource.isNotEmpty
                ? _customSource
                : source,
            isSelected: _selectedIncomeSource == source,
            onTap: () {
              AppHaptics.selectionClick();
              if (source == 'Other') {
                _chooseOtherSource();
              } else {
                _chooseSource(source);
              }
            },
          ),
      ],
    ),
  ];

  /// Names the entry after [source], unless the user already named it.
  void _chooseSource(String source) {
    final current = _descriptionController.text.trim();
    final replaceable = current.isEmpty || _isFilledBySource(current);
    setState(() {
      _chosenIncomeSource = source;
      if (replaceable) _descriptionController.text = source;
    });
  }

  /// Selects "Other" and asks what kind of income it is.
  Future<void> _chooseOtherSource() async {
    _chooseSource('Other');
    if (_customSource.isNotEmpty &&
        _descriptionController.text.trim() == 'Other') {
      _descriptionController.text = _customSource;
    }
    await _hideKeyboard();
    if (!mounted) return;

    _customSourceController.text = _customSource;
    await _showTextSheet(
      title: 'What kind of income is it?',
      fields: [
        _SheetField(
          controller: _customSourceController,
          label: 'Income type',
          hint: 'e.g. Gift, Side job',
          maxLength: kMaxNameLength,
          autofocus: true,
        ),
      ],
    );
    if (!mounted) return;

    final typed = _customSourceController.text.trim();
    setState(() {
      if (typed.isNotEmpty) {
        _descriptionController.text = typed;
      } else if (_descriptionController.text.trim() == _customSource) {
        _descriptionController.text = 'Other';
      }
      _customSource = _incomeSources.contains(typed) ? '' : typed;
    });
  }

  List<Widget> _buildTransferSection(
    Account from,
    Account to,
    List<Account> choices,
    Map<String, double> balances,
  ) {
    final colors = context.kColors;

    Widget wallet(String label, Account account, VoidCallback onTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          decoration: BoxDecoration(
            color: colors.canvas,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Row(
            children: [
              Expanded(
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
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
          Expanded(
            child: _walletMenu(
              choices: choices,
              balances: balances,
              selectedId: from.id,
              onSelected: (id) => setState(() => _selectedAccount = id),
              builder: (open) => wallet('From', from, open),
            ),
          ),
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
          Expanded(child: wallet('To', to, _pickDestination)),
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
    bool iconAfterLabel = false,
  }) {
    final colors = context.kColors;
    // The dropdown shows a wallet name, which can be long, so it may use two
    // lines. The others hold short words that shrink to fit and stay whole.
    final text = Text(
      label,
      maxLines: iconAfterLabel ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: GoogleFonts.dmSans(
        fontSize: 12.5,
        height: 1.15,
        fontWeight: FontWeight.bold,
        color: colors.textPrimary,
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.cardBorder),
        ),
        child: iconAfterLabel
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(child: text),
                  const SizedBox(width: 2),
                  Icon(icon, size: 18, color: colors.textPrimary),
                ],
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: colors.textPrimary),
                    const SizedBox(width: 6),
                    text,
                  ],
                ),
              ),
      ),
    );
  }

  bool get _hasNote {
    if (_notesController.text.trim().isNotEmpty) return true;
    final title = _descriptionController.text.trim();
    return title.isNotEmpty && !_isFilledBySource(title);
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
                  autofocus: field.autofocus,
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
  final bool autofocus;

  const _SheetField({
    required this.controller,
    required this.label,
    required this.hint,
    this.maxLength,
    this.isAmount = false,
    this.autofocus = false,
  });
}
