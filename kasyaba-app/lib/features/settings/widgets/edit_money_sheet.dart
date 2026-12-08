import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../transactions/widgets/wallet_picker_sheet.dart';
import 'edit_sheet.dart';

/// "Edit: Where my money is". Every wallet with its balance, and a way to add
/// a bank or e-wallet. Returns true when saved.
Future<bool> showEditMoneySheet(BuildContext context) async {
  final saved = await showKasyabaSheet<bool>(
    context: context,
    builder: (_) => const EditMoneySheet(),
  );
  return saved ?? false;
}

const String _otherChoice = '__other__';

/// A wallet being added.
class _NewWallet {
  final String type;
  String? choice;
  final name = TextEditingController();
  final amount = TextEditingController();

  _NewWallet(this.type);

  String get resolvedName {
    if (choice == null) return '';
    if (choice == _otherChoice) return name.text.trim();
    return choice!;
  }

  double get value =>
      double.tryParse(amount.text.replaceAll(',', '').trim()) ?? 0;

  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class EditMoneySheet extends ConsumerStatefulWidget {
  const EditMoneySheet({super.key});

  @override
  ConsumerState<EditMoneySheet> createState() => _EditMoneySheetState();
}

class _EditMoneySheetState extends ConsumerState<EditMoneySheet> {
  final Map<String, TextEditingController> _balances = {};
  final List<_NewWallet> _added = [];
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _balances.values) {
      c.dispose();
    }
    for (final w in _added) {
      w.dispose();
    }
    super.dispose();
  }

  static String _plain(double value) => value == 0
      ? ''
      : (value == value.roundToDouble()
            ? value.round().toString()
            : value.toStringAsFixed(2));

  static double _read(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;

  /// One field for each wallet, filled with its balance the first time.
  void _sync(List<Account> accounts, Map<String, double> balances) {
    for (final account in accounts) {
      _balances.putIfAbsent(
        account.id,
        () => TextEditingController(
          text: _plain(CurrencyFormatter.toPesos(balances[account.id] ?? 0).toDouble()),
        ),
      );
    }
  }

  double _total(List<Account> accounts) =>
      accounts.fold<double>(0, (sum, a) => sum + _read(_balances[a.id]!)) +
      _added.fold<double>(0, (sum, w) => sum + w.value);

  String _displayName(Account account) =>
      account.type == 'cash' ? 'Cash' : account.name;

  String? _problem(List<Account> accounts) {
    final taken = {for (final a in accounts) a.name.trim().toLowerCase()};
    final seen = <String>{};
    for (final w in _added) {
      final started = w.choice != null || w.value > 0;
      if (!started) continue;
      final name = w.resolvedName.isNotEmpty
          ? w.resolvedName
          : (w.type == 'bank' ? 'Bank' : 'E-wallet');
      if (w.choice == _otherChoice && w.name.text.trim().isEmpty) {
        return 'Type the name of the ${w.type == 'bank' ? 'bank' : 'e-wallet'}.';
      }
      final key = name.toLowerCase();
      if (taken.contains(key) || !seen.add(key)) {
        return 'You already have $name.';
      }
    }
    return null;
  }

  Future<void> _save(
    List<Account> accounts,
    Map<String, double> balances,
  ) async {
    final problem = _problem(accounts);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final mutator = ref.read(transactionMutatorProvider);
      final now = DateTime.now();
      for (final account in accounts) {
        final recorded = CurrencyFormatter.toPesos(balances[account.id] ?? 0);
        final actual = CurrencyFormatter.toPesos(_read(_balances[account.id]!));
        final difference = actual - recorded;
        if (difference == 0) continue;
        final note =
            'Changed from ${CurrencyFormatter.format(recorded)} to ${CurrencyFormatter.format(actual)}';
        if (difference < 0) {
          await mutator.addExpense(
            accountId: account.id,
            categoryId: 'cat_other',
            categoryName: 'Balance Adjustment',
            amount: difference.abs().toDouble(),
            description: 'Balance Adjustment (Unaccounted)',
            spentAt: now,
            notes: note,
          );
        } else {
          await mutator.addIncome(
            accountId: account.id,
            amount: difference.toDouble(),
            source: 'Balance Adjustment (Unaccounted)',
            receivedAt: now,
            notes: note,
          );
        }
      }
      for (final wallet in _added) {
        final started = wallet.choice != null || wallet.value > 0;
        if (!started) continue;
        final name = wallet.resolvedName.isNotEmpty
            ? wallet.resolvedName
            : (wallet.type == 'bank' ? 'Bank' : 'E-wallet');
        await mutator.createAccount(
          name: name,
          type: wallet.type,
          openingBalance: wallet.value,
        );
      }
      ref.invalidate(accountsProvider);
      ref.invalidate(accountBalancesProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) Navigator.of(context).pop(true);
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

  Future<void> _add() async {
    final type = await showKasyabaSheet<String>(
      context: context,
      builder: (ctx) => AppSheet(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('What are you adding?', style: sheetStrong(ctx, 18)),
            const SizedBox(height: 12),
            ListTile(
              key: const ValueKey('add-type-bank'),
              leading: Icon(walletIcon('bank')),
              title: const Text('A bank'),
              onTap: () => Navigator.of(ctx).pop('bank'),
            ),
            ListTile(
              key: const ValueKey('add-type-ewallet'),
              leading: Icon(walletIcon('ewallet')),
              title: const Text('An e-wallet'),
              onTap: () => Navigator.of(ctx).pop('ewallet'),
            ),
          ],
        ),
      ),
    );
    if (type == null || !mounted) return;
    setState(() => _added.add(_NewWallet(type)));
  }

  Widget _newRow(int index, List<Account> accounts) {
    final colors = context.kColors;
    final wallet = _added[index];
    final isBank = wallet.type == 'bank';
    final owned = {for (final a in accounts) a.name.trim().toLowerCase()};
    final listed = [
      for (final name in isBank ? kBankChoices : kEwalletChoices)
        if (!owned.contains(name.toLowerCase())) name,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(walletIcon(wallet.type), color: colors.textPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('new-wallet-choice-$index'),
                  initialValue: wallet.choice,
                  isExpanded: true,
                  dropdownColor: colors.card,
                  style: sheetStrong(context, 15),
                  hint: Text(isBank ? 'Choose a bank' : 'Choose an e-wallet'),
                  items: [
                    for (final name in listed)
                      DropdownMenuItem(value: name, child: Text(name)),
                    DropdownMenuItem(
                      value: _otherChoice,
                      child: Text(isBank ? 'Other bank' : 'Other e-wallet'),
                    ),
                  ],
                  onChanged: (v) => setState(() => wallet.choice = v),
                ),
              ),
              IconButton(
                key: ValueKey('new-wallet-remove-$index'),
                tooltip: 'Remove',
                onPressed: () => setState(() {
                  _added.removeAt(index).dispose();
                }),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          if (wallet.choice == _otherChoice) ...[
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('new-wallet-name-$index'),
              controller: wallet.name,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isBank ? 'Name of the bank' : 'Name of the e-wallet',
              ),
            ),
          ],
          const SizedBox(height: 8),
          _amountField(
            'new-wallet-amount-$index',
            wallet.amount,
          ),
        ],
      ),
    );
  }

  Widget _amountField(String key, TextEditingController controller) {
    return TextField(
      key: ValueKey(key),
      controller: controller,
      inputFormatters: [currencyAmountInputFormatter],
      keyboardType: TextInputType.number,
      textAlign: TextAlign.end,
      onChanged: (_) => setState(() {}),
      style: sheetStrong(context, 17),
      decoration: InputDecoration(
        isDense: true,
        prefixText: '₱ ',
        prefixStyle: sheetStrong(context, 17),
        hintText: '0',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final accountsAsync = ref.watch(accountsProvider);
    final balancesAsync = ref.watch(accountBalancesProvider);
    final accounts = accountsAsync.valueOrNull;
    final balances = balancesAsync.valueOrNull;
    final ready = accounts != null && balances != null;
    if (ready) _sync(accounts, balances);

    return EditSheetFrame(
      title: 'Edit: Where my money is',
      isSaving: _saving,
      error: _error,
      onSave: ready ? () => _save(accounts, balances) : null,
      footer: 'Saving updates your daily budget right away.',
      child: !ready
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: accountsAsync.hasError || balancesAsync.hasError
                    ? Text(
                        'Could not load your accounts.',
                        style: sheetMuted(context, 14),
                      )
                    : const CircularProgressIndicator(),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.cardBorder),
                  ),
                  child: Column(
                    children: [
                      for (final (i, account) in accounts.indexed) ...[
                        if (i > 0) Container(height: 1, color: colors.divider),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Icon(
                                walletIcon(account.type),
                                color: colors.textPrimary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _displayName(account),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: sheetStrong(context, 15),
                                ),
                              ),
                              SizedBox(
                                width: 140,
                                child: _amountField(
                                  'wallet-amount-${account.id}',
                                  _balances[account.id]!,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      for (final i in List.generate(_added.length, (i) => i)) ...[
                        Container(height: 1, color: colors.divider),
                        _newRow(i, accounts),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('add-bank-or-ewallet'),
                  onPressed: _saving ? null : _add,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add a bank or e-wallet'),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text('Total', style: sheetStrong(context, 16)),
                    const Spacer(),
                    Text(
                      CurrencyFormatter.format(_total(accounts)),
                      key: const ValueKey('money-total'),
                      style: sheetStrong(context, 20),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Fix these if they do not match your real balance.',
                  style: sheetMuted(context, 13),
                ),
              ],
            ),
    );
  }
}
