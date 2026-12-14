import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../dashboard/widgets/move_money_sheet.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/offline/offline_capabilities.dart';
import '../../../core/providers/allocation_provider.dart';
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
import '../widgets/used_up_sheet.dart';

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

/// Adds or edits an expense or other money coming in, or moves money from one
/// part of the split to another.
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
  final _customSourceController = TextEditingController();

  /// The income type the user typed after choosing "Other".
  String _customSource = '';

  TransactionTypeMode _mode = TransactionTypeMode.expense;
  bool get _isExpense => _mode == TransactionTypeMode.expense;
  bool get _isIncome => _mode == TransactionTypeMode.income;
  bool get _isTransfer => _mode == TransactionTypeMode.transfer;

  /// Where money is moved from and to. Null until the user picks.
  String? _moveFrom;
  String? _moveTo;

  bool _isSubmitting = false;
  String? _selectedCategory;
  String? _selectedCategoryName;

  /// What each part of the split gets from new income, as typed: part key to
  /// the amount field. Income is placed by hand, part by part.
  final Map<String, TextEditingController> _allocations = {};

  /// Parts already saved by an attempt that stopped part-way, so trying again
  /// does not add them twice.
  final Set<String> _savedParts = {};

  /// The first real salary replaces the estimate from quick setup. On unless
  /// the user says this is extra money.
  bool _replaceEstimate = true;

  /// The part picked for this expense, when not the category's own.
  String? _chosenExpensePart;
  DateTime _selectedDate = _dateOnly(DateTime.now());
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

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    if (transaction != null) {
      _mode = transaction.isExpense
          ? TransactionTypeMode.expense
          : TransactionTypeMode.income;
    } else if (widget.initialType?.toLowerCase() == 'income') {
      _mode = TransactionTypeMode.income;
    } else if (widget.initialType?.toLowerCase() == 'transfer') {
      _mode = TransactionTypeMode.transfer;
    }

    _selectedCategory = transaction?.categoryId ?? 'cat_food';
    // The server's own name for this category, so it is not shown twice.
    _selectedCategoryName = transaction?.categoryName ?? 'Food';
    _selectedDate = transaction?.date ?? _dateOnly(DateTime.now());

    if (transaction != null) {
      _amountController.text = plainAmount(transaction.amount);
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
  }

  String get _rawAmount => _amountController.text.replaceAll(',', '').trim();

  void _onStateChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _amountController.removeListener(_onStateChange);
    _descriptionController.removeListener(_onStateChange);
    _amountController.dispose();
    _descriptionController.dispose();
    _notesController.dispose();
    _customSourceController.dispose();
    for (final controller in _allocations.values) {
      controller.dispose();
    }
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
    final placing = ref.read(allocationProvider).valueOrNull;
    if (_allocating(placing) && _leftToPlace(placing) != 0) {
      KasyabaToast.showError(
        context,
        'Place all of the income in the parts first.',
      );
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
    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
        0.0;
    final description = _descriptionController.text.trim();
    final notes = _notesController.text.trim();
    final incomeSource = _incomeSourceValue;
    final isScheduled = _isFutureDate(_selectedDate);
    final existing = widget.transaction;
    final split = ref.read(allocationProvider).valueOrNull;

    // Asked before anything is saved: which part makes up what is missing.
    Cover? cover;
    if (isExpense && !isScheduled && split != null && split.isPaid) {
      final part = _partFor(
        split,
        categoryIdToUse,
        _selectedCategoryName ?? '',
      );
      if (part != null && part.isSavings) {
        // Savings has nothing to fall back on.
        final available = part.left + _alreadyCounted(part.key);
        if (CurrencyFormatter.toCentavos(amount) >
            CurrencyFormatter.toCentavos(available)) {
          KasyabaToast.showError(
            context,
            '${part.name} only has '
            '${CurrencyFormatter.format(available > 0 ? available : 0)}.',
          );
          return;
        }
      } else if (part != null) {
        final available = part.left + _alreadyCounted(part.key);
        final short = amount - (available > 0 ? available : 0);
        if (CurrencyFormatter.toCentavos(short) > 0) {
          await _hideKeyboard();
          if (!mounted) return;
          final choice = await showUsedUpSheet(
            context,
            summary: split,
            part: part,
            available: available,
            amount: amount,
          );
          if (choice == null || !mounted) return;
          cover = choice.cover;
        }
      }
    }
    setState(() => _isSubmitting = true);

    try {
      final mutator = ref.read(transactionMutatorProvider);
      TransactionSaveStatus? saveStatus;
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
            coverFrom: cover?.fromKey,
            bucketKey: _chosenExpensePart,
            categoryId: categoryIdToUse,
            amount: amount,
            description: description.isNotEmpty ? description : 'Expense',
            spentAt: _selectedDate,
            notes: notes,
          );
        } else {
          await mutator.updateIncome(
            id: existing.id,
            amount: amount,
            source: incomeSource,
            receivedAt: _selectedDate,
            notes: notes,
          );
        }
      } else if (isExpense) {
        saveStatus = await mutator.addExpense(
          coverFrom: cover?.fromKey,
          bucketKey: _chosenExpensePart,
          categoryId: categoryIdToUse,
          categoryName: _selectedCategoryName,
          amount: amount,
          description: description.isNotEmpty ? description : 'Expense',
          spentAt: _selectedDate,
          notes: notes,
        );
      } else if (_allocating(split)) {
        // One entry for each part that gets some of it. The first real salary
        // replaces the estimate once, with the first of them.
        var replace = _replacesEstimate(split) && _savedParts.isEmpty;
        for (final part in split!.parts) {
          final share = _allocatedTo(part.key);
          if (CurrencyFormatter.toCentavos(share) <= 0) continue;
          // Saved on an earlier try that stopped part-way: not added twice.
          if (_savedParts.contains(part.key)) continue;
          final status = await mutator.addIncome(
            bucketKey: part.key,
            amount: share,
            source: incomeSource,
            receivedAt: _selectedDate,
            notes: notes,
            replacesEstimate: replace,
          );
          replace = false;
          _savedParts.add(part.key);
          if (status == TransactionSaveStatus.queued) {
            saveStatus = TransactionSaveStatus.queued;
          }
        }
        saveStatus ??= TransactionSaveStatus.saved;
      } else {
        saveStatus = await mutator.addIncome(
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

        final createdId = existing == null && isExpense
            ? mutator.lastCreatedExpenseId
            : null;
        if (cover != null && createdId != null) {
          _offerUndo(cover, createdId);
        } else if (isExpense) {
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

  /// The part this expense comes out of: the one picked, else the one it was
  /// saved with, else its category's.
  SplitPart? _partFor(SplitSummary? split, String categoryId, String name) {
    if (split == null) return null;
    final saved = widget.transaction;
    return split.part(_chosenExpensePart) ??
        (saved != null && saved.categoryId == categoryId
            ? split.part(saved.bucketKey)
            : null) ??
        split.partForCategoryId(categoryId, name);
  }

  Future<void> _pickExpensePart(SplitSummary split, SplitPart current) async {
    await _hideKeyboard();
    if (!mounted) return;
    final key = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => AppSheet(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Take this one from',
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: sheetContext.kColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final part in split.parts)
                  CategoryChoicePill(
                    key: ValueKey('from-choice-${part.key}'),
                    label: split.isPaid
                        ? '${part.name} · '
                              '${CurrencyFormatter.format(part.left)}'
                        : part.name,
                    isSelected: part.key == current.key,
                    onTap: () => Navigator.of(sheetContext).pop(part.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (key != null && mounted) setState(() => _chosenExpensePart = key);
  }

  /// The edited expense is already taken out of its part.
  double _alreadyCounted(String partKey) {
    final saved = widget.transaction;
    return saved != null &&
            saved.status == 'posted' &&
            saved.bucketKey == partKey
        ? saved.amount
        : 0;
  }

  bool get _looksLikePay =>
      _selectedIncomeSource == 'Salary' || _selectedIncomeSource == 'Allowance';

  /// New income is placed by hand, part by part. A saved entry is edited as it
  /// is, with no placing.
  bool _allocating(SplitSummary? split) =>
      _isIncome &&
      split != null &&
      split.isConfigured &&
      widget.transaction == null;

  TextEditingController _fieldFor(String key) => _allocations.putIfAbsent(key, () {
    final controller = TextEditingController();
    controller.addListener(_onStateChange);
    return controller;
  });

  /// What was typed for a part, 0 when empty.
  double _allocatedTo(String key) =>
      double.tryParse(
        (_allocations[key]?.text ?? '').replaceAll(',', '').trim(),
      ) ??
      0;

  /// The amount less what the parts were given, in centavos: 0 when every peso
  /// has a place, negative when more was given out than there is.
  int _leftToPlace(SplitSummary? split) {
    final placed = (split?.parts ?? const <SplitPart>[]).fold<int>(
      0,
      (sum, p) => sum + CurrencyFormatter.toCentavos(_allocatedTo(p.key)),
    );
    return CurrencyFormatter.toCentavos(double.tryParse(_rawAmount) ?? 0) -
        placed;
  }

  /// This income is the first real salary and replaces the estimate.
  bool _replacesEstimate(SplitSummary? split) =>
      split != null &&
      split.isEstimate &&
      _looksLikePay &&
      _replaceEstimate &&
      !_isFutureDate(_selectedDate);

  /// "₱500 taken from Savings", with a way to take it back.
  void _offerUndo(Cover cover, String expenseId) {
    final messenger = ScaffoldMessenger.of(context);
    final mutator = ref.read(transactionMutatorProvider);
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          '${CurrencyFormatter.format(cover.amount)} taken from ${cover.name}',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await mutator.deleteExpense(expenseId);
            } catch (_) {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Could not undo. Delete it in Activity.'),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isOnline = ref.watch(isOnlineProvider);
    final isEditing = widget.transaction != null;
    final queueableAction = _isExpense
        ? OfflineAction.addExpense
        : OfflineAction.addIncome;
    final split = ref.watch(allocationProvider).valueOrNull;

    final fetchedCategories = ref.watch(categoriesProvider).valueOrNull;
    final categories = (fetchedCategories == null || fetchedCategories.isEmpty)
        ? defaultCategoriesList
        : fetchedCategories;

    final inputAmount = double.tryParse(_rawAmount) ?? 0.0;
    // Which part an expense comes out of, and what that leaves in it.
    final selected = _isExpense ? _selectedFrom(categories) : null;
    // A saved expense keeps its part until its category changes.
    final part = selected == null
        ? null
        : _partFor(split, selected.id, selected.name);
    final available = part == null
        ? 0.0
        : part.left + _alreadyCounted(part.key);
    final afterPart = available - inputAmount;
    final goesBelowZero =
        part != null && (split?.isPaid ?? false) && afterPart < -0.005;

    final unplaced = _allocating(split) && _leftToPlace(split) != 0;
    final move = _isTransfer ? _moveChoice(split) : null;
    final canMove =
        move != null &&
        isOnline &&
        inputAmount > 0 &&
        CurrencyFormatter.toCentavos(inputAmount) <=
            CurrencyFormatter.toCentavos(move.from.left);

    final String buttonLabel;
    if (_isTransfer) {
      buttonLabel = 'Move money';
    } else if (isEditing) {
      buttonLabel = _isExpense ? 'Update expense' : 'Update income';
    } else {
      buttonLabel = _isExpense ? 'Save expense' : 'Save income';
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
                                  _isExpense ? 'Edit Expense' : 'Edit Income',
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
                                // A saved entry cannot become a transfer.
                                items: [
                                  'Expense',
                                  'Income',
                                  if (!isEditing) 'Transfer',
                                ],
                                selectedIndex: _mode.index,
                                onChanged: (idx) => _switchMode(
                                  TransactionTypeMode.values[idx],
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildAmountField(autofocus: !isEditing),
                              if (part != null)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        (split?.isPaid ?? false)
                                            ? 'From ${part.name}: '
                                                  '${CurrencyFormatter.format(available)} → '
                                                  '${CurrencyFormatter.format(afterPart)}'
                                            : 'From ${part.name}',
                                        key: const ValueKey('from-part'),
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.dmSans(
                                          fontSize: 13,
                                          color: goesBelowZero
                                              ? colors.danger
                                              : colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (split?.isPaid ?? false)
                                      FormulaExamples.afterSpending(
                                        available,
                                        (CurrencyFormatter.toCentavos(
                                                  available,
                                                ) -
                                                CurrencyFormatter.toCentavos(
                                                  afterPart,
                                                )) /
                                            100,
                                        afterPart,
                                      ),
                                    TextButton(
                                      key: const ValueKey('change-from'),
                                      onPressed: () =>
                                          _pickExpensePart(split!, part),
                                      child: const Text('Change'),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 10),
                              if (_isExpense)
                                ..._buildCategorySection(categories)
                              else if (_isIncome) ...[
                                ..._buildSourceSection(),
                                ..._buildDestinationSection(split),
                              ] else
                                ..._buildMoveSection(move, inputAmount),
                              const SizedBox(height: 10),
                              // A move happens now and keeps no date or note.
                              if (!_isTransfer)
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: _buildDetailPill(
                                        icon: Icons.calendar_today_outlined,
                                        label: _formatDateDisplay(
                                          _selectedDate,
                                        ),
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
                                if (_isTransfer)
                                  const NeedsInternetNotice(
                                    message:
                                        'Moving money needs an internet connection.',
                                  )
                                else if (isEditing)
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
                          onPressed:
                              _isSubmitting ||
                                  unplaced ||
                                  (isEditing && !isOnline) ||
                                  (_isTransfer && !canMove)
                              ? null
                              : _isTransfer
                              ? () => _saveMove(move!, inputAmount)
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

  /// The two parts of a move: spending money into Savings unless changed.
  /// Null before the pay is in, when there is nothing to move.
  ({
    SplitPart from,
    SplitPart to,
    List<SplitPart> sources,
    List<SplitPart> targets,
  })?
  _moveChoice(SplitSummary? split) {
    if (split == null || !split.isPaid || split.parts.length < 2) return null;
    final sources = [
      for (final p in split.parts)
        if (p.left > 0) p,
    ];
    if (sources.isEmpty) return null;
    final from =
        sources.where((p) => p.key == _moveFrom).firstOrNull ??
        sources.where((p) => !p.isSavings).firstOrNull ??
        sources.first;
    final targets = [
      for (final p in split.parts)
        if (p.key != from.key) p,
    ];
    final to =
        targets.where((p) => p.key == _moveTo).firstOrNull ??
        targets.where((p) => p.isSavings).firstOrNull ??
        targets.first;
    return (from: from, to: to, sources: sources, targets: targets);
  }

  List<Widget> _buildMoveSection(
    ({
      SplitPart from,
      SplitPart to,
      List<SplitPart> sources,
      List<SplitPart> targets,
    })?
    move,
    double amount,
  ) {
    final colors = context.kColors;
    TextStyle note(Color color) =>
        GoogleFonts.dmSans(fontSize: 13, color: color);
    if (move == null) {
      return [
        Text(
          'You can move money once your pay is in.',
          key: const ValueKey('transfer-nothing'),
          textAlign: TextAlign.center,
          style: note(colors.textSecondary),
        ),
      ];
    }
    return [
      PartChoices(
        label: 'From',
        parts: move.sources,
        selected: move.from,
        keyPrefix: 'transfer-from',
        text: (p) => '${p.name} · ${CurrencyFormatter.format(p.left)}',
        onPick: (p) => setState(() => _moveFrom = p.key),
      ),
      const SizedBox(height: 12),
      PartChoices(
        label: 'To',
        parts: move.targets,
        selected: move.to,
        keyPrefix: 'transfer-to',
        text: (p) => p.name,
        onPick: (p) => setState(() => _moveTo = p.key),
      ),
      if (CurrencyFormatter.toCentavos(amount) >
          CurrencyFormatter.toCentavos(move.from.left)) ...[
        const SizedBox(height: 8),
        Text(
          '${move.from.name} only has '
          '${CurrencyFormatter.format(move.from.left)}.',
          style: note(colors.danger),
        ),
      ],
      if (move.from.isSavings || move.from.isNeeds) ...[
        const SizedBox(height: 8),
        Text(
          touchWarning(move.from),
          key: const ValueKey('transfer-warning'),
          style: note(colors.warning),
        ),
      ],
    ];
  }

  Future<void> _saveMove(
    ({
      SplitPart from,
      SplitPart to,
      List<SplitPart> sources,
      List<SplitPart> targets,
    })
    move,
    double amount,
  ) async {
    await _hideKeyboard();
    if (!mounted) return;
    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(splitActionsProvider)
          .move(fromKey: move.from.key, toKey: move.to.key, amount: amount);
      if (!mounted) return;
      KasyabaToast.showSuccess(
        context,
        'Money moved',
        subtitle:
            '${CurrencyFormatter.format(amount)} from ${move.from.name} to '
            '${move.to.name}',
      );
      _handleClose();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not move the money.'),
      );
    }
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
                keyboardType: kAmountKeyboard,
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
      _chosenExpensePart = null;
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
          hint: 'e.g. Gift, Side job, etc.',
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

  List<Widget> _buildDestinationSection(SplitSummary? split) {
    if (!_allocating(split)) return const [];
    final colors = context.kColors;
    final left = _leftToPlace(split);
    final entered = CurrencyFormatter.toCentavos(
      double.tryParse(_rawAmount) ?? 0,
    );
    final status = entered <= 0
        ? 'Enter the amount, then place it in the parts.'
        : left == 0
        ? 'Every peso has a place.'
        : left > 0
        ? '${CurrencyFormatter.format(left / 100)} left to place.'
        : 'Over by ${CurrencyFormatter.format(-left / 100)}.';
    final tone = entered > 0 && left == 0
        ? colors.success
        : left < 0
        ? colors.danger
        : colors.textSecondary;
    OutlineInputBorder pill(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: color),
    );
    return [
      const SizedBox(height: 10),
      _sectionLabel('Where should it go?'),
      Text(
        'Choose how much goes to each part. It has to add up to the amount.',
        style: GoogleFonts.dmSans(
          fontSize: 12.5,
          height: 1.35,
          color: colors.textSecondary,
        ),
      ),
      const SizedBox(height: 6),
      for (final part in split!.parts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  part.name,
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (left > 0)
                TextButton(
                  key: ValueKey('allocate-rest-${part.key}'),
                  onPressed: () => _fieldFor(part.key).text = plainAmount(
                    (CurrencyFormatter.toCentavos(_allocatedTo(part.key)) +
                            left) /
                        100,
                  ),
                  child: const Text('Rest'),
                ),
              SizedBox(
                width: 130,
                child: TextField(
                  key: ValueKey('allocate-${part.key}'),
                  controller: _fieldFor(part.key),
                  textAlign: TextAlign.right,
                  keyboardType: kAmountKeyboard,
                  inputFormatters: [currencyAmountInputFormatter],
                  style: GoogleFonts.dmSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    hintText: '0',
                    prefixText: '\u20b1 ',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    enabledBorder: pill(colors.cardBorder),
                    focusedBorder: pill(colors.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: Text(
              status,
              key: const ValueKey('allocate-status'),
              style: GoogleFonts.dmSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tone,
              ),
            ),
          ),
          FormulaExamples.leftToPlace(entered / 100, [
            for (final part in split.parts) _allocatedTo(part.key),
          ]),
        ],
      ),
      // The first real salary replaces the estimate, once.
      if (split.isEstimate && _looksLikePay && !_isFutureDate(_selectedDate))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This is my first real salary',
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Replaces your estimated '
                      '${CurrencyFormatter.format(split.estimateAmount!)} so '
                      'the same money is not counted twice. Turn it off if '
                      'this is extra money.',
                      style: GoogleFonts.dmSans(
                        fontSize: 12.5,
                        height: 1.35,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                key: const ValueKey('replace-estimate'),
                value: _replaceEstimate,
                onChanged: (on) => setState(() => _replaceEstimate = on),
              ),
            ],
          ),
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
        _SheetField(
          controller: _descriptionController,
          label: 'Name (optional)',
          hint: _isExpense ? 'e.g. Movie night' : 'e.g. Salary',
          maxLength: kMaxDescriptionLength,
        ),
        _SheetField(
          controller: _notesController,
          label: 'More details',
          hint: 'Optional',
          maxLength: kMaxNotesLength,
        ),
      ],
    );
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
                  keyboardType: TextInputType.text,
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
  final bool autofocus;

  const _SheetField({
    required this.controller,
    required this.label,
    required this.hint,
    this.maxLength,
    this.autofocus = false,
  });
}
