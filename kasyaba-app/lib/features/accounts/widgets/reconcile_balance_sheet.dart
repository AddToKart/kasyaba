import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../core/utils/validated_input.dart';

/// Shows the 1-Tap Wallet Balance Reconciliation modal sheet.
Future<void> showReconcileBalanceSheet(
  BuildContext context, {
  Account? targetAccount,
}) {
  return showKasyabaSheet(
    context: context,
    builder: (ctx) => ReconcileBalanceSheet(initialAccount: targetAccount),
  );
}

class ReconcileBalanceSheet extends ConsumerStatefulWidget {
  final Account? initialAccount;

  const ReconcileBalanceSheet({super.key, this.initialAccount});

  @override
  ConsumerState<ReconcileBalanceSheet> createState() =>
      _ReconcileBalanceSheetState();
}

class _ReconcileBalanceSheetState extends ConsumerState<ReconcileBalanceSheet> {
  final _actualBalanceController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  Account? _selectedAccount;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.initialAccount;
    _actualBalanceController.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _actualBalanceController.removeListener(_onInputChanged);
    _actualBalanceController.dispose();
    super.dispose();
  }

  Future<void> _handleSync(
    Account account,
    double recordedBalance,
    double actualBalance,
    double discrepancy,
  ) async {
    if (!_formKey.currentState!.validate()) return;
    if (CurrencyFormatter.toPesos(discrepancy) == 0) return;

    setState(() => _isSubmitting = true);
    final now = DateTime.now();
    final formattedRecorded = CurrencyFormatter.format(recordedBalance);
    final formattedActual = CurrencyFormatter.format(actualBalance);

    try {
      final mutator = ref.read(transactionMutatorProvider);

      if (discrepancy < 0) {
        await mutator.addExpense(
          accountId: account.id,
          categoryId: 'cat_other',
          categoryName: 'Balance Adjustment',
          amount: discrepancy.abs(),
          description: 'Balance Adjustment (Unaccounted)',
          spentAt: now,
          notes: 'Changed from $formattedRecorded to $formattedActual',
        );
      } else {
        await mutator.addIncome(
          accountId: account.id,
          amount: discrepancy,
          source: 'Balance Adjustment (Unaccounted)',
          receivedAt: now,
          notes: 'Changed from $formattedRecorded to $formattedActual',
        );
      }

      if (mounted) {
        // Toast first: the sheet's own context unmounts right after the pop.
        KasyabaToast.showSuccess(
          context,
          '${account.name} fixed to $formattedActual',
          subtitle:
              '${discrepancy < 0 ? '-' : '+'}${CurrencyFormatter.format(discrepancy.abs())} logged',
        );
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(
            error,
            fallback: 'Could not fix the balance. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  IconData _iconForType(String type) {
    return switch (type) {
      'bank' => Icons.account_balance_rounded,
      'ewallet' => Icons.phone_android_rounded,
      'other' => Icons.wallet_rounded,
      _ => Icons.payments_rounded,
    };
  }

  EdgeInsets _sheetPadding(BuildContext context, {double bottom = 20}) {
    return EdgeInsets.fromLTRB(
      20,
      0,
      20,
      bottom +
          MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.paddingOf(context).bottom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final balancesAsync = ref.watch(accountBalancesProvider);
    final balances = balancesAsync.valueOrNull ?? const <String, double>{};

    return accountsAsync.when(
      loading: () => AppSheet(
        color: context.kColors.canvas,
        padding: _sheetPadding(context),
        child: const KasyabaLoadingSkeleton(lines: 5),
      ),
      error: (error, _) => AppSheet(
        color: context.kColors.canvas,
        padding: _sheetPadding(context),
        child: KasyabaErrorCard(
          message: friendlyErrorMessage(
            error,
            fallback: 'Could not load accounts.',
          ),
          onRetry: () {
            ref.invalidate(accountsProvider);
            ref.invalidate(accountBalancesProvider);
          },
        ),
      ),
      data: (accounts) {
        if (accounts.isEmpty) {
          return AppSheet(
            color: context.kColors.canvas,
            padding: _sheetPadding(context),
            child: const KasyabaEmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No wallets to fix',
              message: 'Add an account first, then come back to audit it.',
            ),
          );
        }

        final selected =
            _selectedAccount != null &&
                accounts.any((a) => a.id == _selectedAccount!.id)
            ? accounts.firstWhere((a) => a.id == _selectedAccount!.id)
            : accounts.first;

        final recordedBalance = balances[selected.id] ?? 0.0;
        final rawInput = _actualBalanceController.text.trim();
        final actualBalance = double.tryParse(rawInput);
        final hasInput = rawInput.isNotEmpty && actualBalance != null;
        final discrepancy = hasInput ? (actualBalance - recordedBalance) : null;
        final canSync =
            !_isSubmitting && discrepancy != null && discrepancy.abs() >= 0.005;

        return AppSheet(
          color: context.kColors.canvas,
          padding: _sheetPadding(context),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: context.kColors.successTint,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: context.kColors.success.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: Icon(
                            Icons.tune_rounded,
                            color: context.kColors.success,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Fix balance',
                                      style: GoogleFonts.bricolageGrotesque(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        color: context.kColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: context.kColors.successTint,
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Text(
                                      'QUICK AUDIT',
                                      style: GoogleFonts.dmSans(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: context.kColors.success,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Make the app match the money you really have',
                                style: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  color: context.kColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close_rounded, size: 20),
                          color: context.kColors.textSecondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (accounts.length > 1) ...[
                      _sectionLabel('WHICH WALLET?'),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: context.kColors.inputFill,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: context.kColors.cardBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<Account>(
                            value: selected,
                            isExpanded: true,
                            dropdownColor: context.kColors.card,
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: context.kColors.textSecondary,
                            ),
                            items: accounts.map((acc) {
                              final accBal = balances[acc.id] ?? 0.0;
                              return DropdownMenuItem<Account>(
                                value: acc,
                                child: Row(
                                  children: [
                                    Icon(
                                      _iconForType(acc.type),
                                      size: 16,
                                      color: context.kColors.success,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        acc.name,
                                        style: GoogleFonts.dmSans(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: context.kColors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      CurrencyFormatter.format(accBal),
                                      style: GoogleFonts.dmSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures:
                                            CurrencyFormatter.tabularFigures,
                                        color: context.kColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                            onChanged: (newAcc) {
                              if (newAcc != null) {
                                setState(() => _selectedAccount = newAcc);
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.kColors.card,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: context.kColors.cardBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sectionLabel('RECORDED APP BALANCE'),
                              const SizedBox(height: 4),
                              Text(
                                CurrencyFormatter.format(recordedBalance),
                                style: GoogleFonts.bricolageGrotesque(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                  fontFeatures:
                                      CurrencyFormatter.tabularFigures,
                                  color: context.kColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: context.kColors.canvas,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: context.kColors.cardBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _iconForType(selected.type),
                                  size: 14,
                                  color: context.kColors.success,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  selected.name,
                                  style: GoogleFonts.dmSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.kColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _sectionLabel('ACTUAL REAL-WORLD BALANCE'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _actualBalanceController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [currencyAmountInputFormatter],
                      autofocus: true,
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        fontFeatures: CurrencyFormatter.tabularFigures,
                        color: context.kColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(left: 16, right: 6),
                          child: Text(
                            '₱',
                            style: GoogleFonts.dmSans(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: context.kColors.success,
                              fontFeatures: CurrencyFormatter.tabularFigures,
                            ),
                          ),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 0,
                        ),
                        hintText: '0.00',
                        hintStyle: GoogleFonts.bricolageGrotesque(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: context.kColors.icon.withValues(alpha: 0.4),
                          fontFeatures: CurrencyFormatter.tabularFigures,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        filled: true,
                        fillColor: context.kColors.inputFill,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: context.kColors.cardBorder,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: context.kColors.cardBorder,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: context.kColors.icon,
                            width: 1.5,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter your actual real-world balance';
                        }
                        final parsed = double.tryParse(value.trim());
                        if (parsed == null || !parsed.isFinite) {
                          return 'Enter a valid monetary amount';
                        }
                        if (parsed < 0) {
                          return 'Balance cannot be negative';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    if (discrepancy == null)
                      _InfoCard(
                        background: context.kColors.card,
                        border: context.kColors.cardBorder,
                        icon: Icons.info_outline_rounded,
                        iconColor: context.kColors.textSecondary,
                        title: null,
                        titleColor: context.kColors.textPrimary,
                        message:
                            'Type how much you really have, and we will show the difference.',
                        messageColor: context.kColors.textSecondary,
                      )
                    else if (CurrencyFormatter.toPesos(discrepancy) == 0)
                      _InfoCard(
                        background: context.kColors.successTint,
                        border: context.kColors.success,
                        icon: Icons.check_circle_rounded,
                        iconColor: context.kColors.success,
                        title: 'Already matches (no difference)',
                        titleColor: context.kColors.success,
                        message:
                            'Recorded app balance matches your physical wallet exactly.',
                        messageColor: context.kColors.textSecondary,
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: discrepancy < 0
                              ? context.kColors.dangerTint
                              : context.kColors.successTint,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: discrepancy < 0
                                ? context.kColors.danger.withValues(alpha: 0.55)
                                : context.kColors.success.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  discrepancy < 0
                                      ? Icons.trending_down_rounded
                                      : Icons.trending_up_rounded,
                                  size: 18,
                                  color: discrepancy < 0
                                      ? context.kColors.danger
                                      : context.kColors.success,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    discrepancy < 0
                                        ? 'Difference: -${CurrencyFormatter.format(discrepancy.abs())}'
                                        : 'Difference: +${CurrencyFormatter.format(discrepancy)}',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures:
                                          CurrencyFormatter.tabularFigures,
                                      color: discrepancy < 0
                                          ? context.kColors.danger
                                          : context.kColors.success,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              discrepancy < 0
                                  ? 'App shows ${CurrencyFormatter.format(discrepancy.abs())} more than you really have. Tapping Fix my balance saves the difference as a spending, so your records add up.'
                                  : 'You have ${CurrencyFormatter.format(discrepancy)} more than the app shows. Tapping Fix my balance saves the difference as money received, so your records add up.',
                              style: GoogleFonts.dmSans(
                                fontSize: 11.5,
                                height: 1.4,
                                color: context.kColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                    PillButton(
                      label: discrepancy != null && CurrencyFormatter.toPesos(discrepancy) == 0
                          ? 'Balances Already Match'
                          : 'Fix my balance',
                      isLoading: _isSubmitting,
                      onPressed: canSync
                          ? () {
                              AppHaptics.mediumImpact();
                              _handleSync(
                                selected,
                                recordedBalance,
                                actualBalance!,
                                discrepancy,
                              );
                            }
                          : null,
                    ),
                  ],
                ),
              ),
        );
      },
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        color: context.kColors.textSecondary,
        letterSpacing: 0.8,
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final Color background;
  final Color border;
  final IconData icon;
  final Color iconColor;
  final String? title;
  final Color titleColor;
  final String message;
  final Color messageColor;

  const _InfoCard({
    required this.background,
    required this.border,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.titleColor,
    required this.message,
    required this.messageColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: GoogleFonts.dmSans(
                    fontSize: 11.5,
                    color: messageColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
