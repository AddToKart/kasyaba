import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pill_button.dart';
import 'category_picker_sheet.dart';

// A wallet can be picked before it exists. Its id then carries what is needed
// to create it, which only happens once something is saved to it.
const String _newWalletPrefix = 'new:';

Account newWalletChoice(String type, String name) =>
    Account(id: '$_newWalletPrefix$type:$name', name: name, type: type);

/// The wallet to create for [id], or null when it already exists.
Account? parseNewWalletChoice(String id) {
  if (!id.startsWith(_newWalletPrefix)) return null;
  final rest = id.substring(_newWalletPrefix.length);
  final split = rest.indexOf(':');
  if (split <= 0 || split == rest.length - 1) return null;
  return newWalletChoice(rest.substring(0, split), rest.substring(split + 1));
}

const List<(String type, String name)> _starterWallets = [
  ('cash', 'Cash on hand'),
  ('bank', 'Bank'),
  ('ewallet', 'E-wallet'),
];

/// The two most used banks. Any other bank is typed in under "Other banks".
const List<String> kBankChoices = ['BDO', 'BPI'];

const List<String> kEwalletChoices = ['GCash', 'Maya', 'GrabPay', 'ShopeePay'];

bool _sameName(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

/// The user's wallets, plus an empty Cash, Bank or E-wallet for each kind they
/// do not have yet, in that order.
List<Account> walletChoices(List<Account> accounts) {
  final choices = <Account>[];
  for (final (type, name) in _starterWallets) {
    final owned = accounts.where((a) => a.type == type);
    if (owned.isNotEmpty) {
      choices.addAll(owned);
    } else if (!accounts.any((a) => _sameName(a.name, name))) {
      choices.add(newWalletChoice(type, name));
    }
  }
  choices.addAll(accounts.where((a) => !choices.any((c) => c.id == a.id)));
  return choices;
}

IconData walletIcon(String type) => switch (type) {
  'bank' => Icons.account_balance_outlined,
  'ewallet' => Icons.phone_android_rounded,
  'cash' => Icons.payments_outlined,
  _ => Icons.account_balance_wallet_outlined,
};

/// Where a transfer goes: the user's wallets, then common banks and e-wallets,
/// laid out like the category picker. Returns null when dismissed.
Future<Account?> showTransferDestinationSheet(
  BuildContext context, {
  required List<Account> accounts,
  required Account? from,
  required String? selectedId,
}) {
  return showKasyabaSheet<Account>(
    context: context,
    builder: (_) => _DestinationSheet(
      accounts: accounts,
      from: from,
      selectedId: selectedId,
    ),
  );
}

class _WalletGroup {
  final String title;
  final String type;
  final List<Account> wallets;

  /// Whether the user can type a name that is not listed.
  final bool canAdd;

  const _WalletGroup(
    this.title,
    this.type,
    this.wallets, {
    this.canAdd = false,
  });
}

class _DestinationSheet extends StatefulWidget {
  final List<Account> accounts;
  final Account? from;
  final String? selectedId;

  const _DestinationSheet({
    required this.accounts,
    required this.from,
    required this.selectedId,
  });

  @override
  State<_DestinationSheet> createState() => _DestinationSheetState();
}

class _DestinationSheetState extends State<_DestinationSheet> {
  String _query = '';

  bool _isSource(Account account) => account.id == widget.from?.id;

  List<Account> _owned(String type) => [
    for (final account in widget.accounts)
      if (account.type == type && !_isSource(account)) account,
  ];

  /// Common names the user has no wallet for.
  List<Account> _suggested(String type, List<String> names) => [
    for (final name in names)
      if (!widget.accounts.any((a) => _sameName(a.name, name)) &&
          !_sameName(widget.from?.name ?? '', name))
        newWalletChoice(type, name),
  ];

  List<_WalletGroup> _groups() => [
    // Cash stays available so that a bank withdrawal can still be recorded.
    _WalletGroup('Cash on hand', 'cash', [
      ..._owned('cash'),
      if (!widget.accounts.any((a) => a.type == 'cash') &&
          widget.from?.type != 'cash')
        newWalletChoice('cash', 'Cash on hand'),
    ]),
    _WalletGroup('Banks', 'bank', [
      ..._owned('bank'),
      ..._suggested('bank', kBankChoices),
    ], canAdd: true),
    _WalletGroup('E-wallets', 'ewallet', [
      ..._owned('ewallet'),
      ..._suggested('ewallet', kEwalletChoices),
    ], canAdd: true),
    _WalletGroup('Other', 'other', _owned('other')),
  ];

  Future<void> _addNew(_WalletGroup group) async {
    final name = await showKasyabaSheet<String>(
      context: context,
      builder: (_) => _NewWalletNameSheet(type: group.type),
    );
    if (name == null || !mounted) return;

    // Reuse a wallet with that name instead of making a second one.
    final owned = widget.accounts.where((a) => _sameName(a.name, name));
    final choice = owned.isNotEmpty
        ? owned.first
        : newWalletChoice(group.type, name);
    Navigator.of(context).pop(choice);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final query = _query.trim().toLowerCase();
    final groups = [
      for (final group in _groups())
        (
          group,
          group.wallets
              .where((w) => w.name.toLowerCase().contains(query))
              .toList(),
        ),
    ].where((e) => e.$2.isNotEmpty || (query.isEmpty && e.$1.canAdd)).toList();

    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: color),
    );

    return AppSheet(
      color: colors.card,
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Transfer to',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'A wallet you do not have yet is added when you save.',
            style: GoogleFonts.dmSans(
              fontSize: 13,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('wallet-search'),
            onChanged: (value) => setState(() => _query = value),
            style: GoogleFonts.dmSans(color: colors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: colors.canvas,
              hintText: 'Search bank or e-wallet',
              hintStyle: GoogleFonts.dmSans(color: colors.textSecondary),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: colors.textSecondary,
              ),
              enabledBorder: border(colors.cardBorder),
              focusedBorder: border(colors.cardBorderStrong),
            ),
          ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No wallet matches "${_query.trim()}".',
                style: GoogleFonts.dmSans(color: colors.textSecondary),
              ),
            ),
          for (final (group, wallets) in groups) ...[
            const SizedBox(height: 16),
            Text(
              group.title,
              style: GoogleFonts.dmSans(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final wallet in wallets)
                  CategoryChoicePill(
                    label: wallet.name,
                    isSelected: wallet.id == widget.selectedId,
                    onTap: () => Navigator.of(context).pop(wallet),
                  ),
                if (query.isEmpty && group.canAdd)
                  CategoryChoicePill(
                    label: group.type == 'bank' ? 'Other banks' : 'Add more',
                    isSelected: false,
                    icon: Icons.add_rounded,
                    onTap: () => _addNew(group),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NewWalletNameSheet extends StatefulWidget {
  final String type;

  const _NewWalletNameSheet({required this.type});

  @override
  State<_NewWalletNameSheet> createState() => _NewWalletNameSheetState();
}

class _NewWalletNameSheetState extends State<_NewWalletNameSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isBank = widget.type == 'bank';

    return AppSheet(
      color: colors.card,
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isBank ? 'Add a bank' : 'Add an e-wallet',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('new-wallet-name'),
            controller: _name,
            autofocus: true,
            maxLength: 100,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _done(),
            style: GoogleFonts.dmSans(color: colors.textPrimary),
            decoration: InputDecoration(
              labelText: isBank ? 'Bank name' : 'E-wallet name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 16),
          PillButton(
            label: 'Use this wallet',
            onPressed: _name.text.trim().isEmpty ? null : _done,
          ),
        ],
      ),
    );
  }
}
