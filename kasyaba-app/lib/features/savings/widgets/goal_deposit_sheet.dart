import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/percent.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/popup_form.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../../core/utils/validated_input.dart';

/// ─────────────────────────────────────────────────────────────
///  Goal Deposit Modal (Figma Node 42:6619)
/// ─────────────────────────────────────────────────────────────
void showGoalDepositSheet(BuildContext context, SavingsGoal goal) {
  showKasyabaSheet<void>(
    context: context,
    builder: (ctx) => _GoalDepositModal(goal: goal),
  );
}

class GoalDepositSheet {
  static void show(BuildContext context, SavingsGoal goal) {
    showGoalDepositSheet(context, goal);
  }
}

class _GoalDepositModal extends ConsumerStatefulWidget {
  final SavingsGoal goal;

  const _GoalDepositModal({required this.goal});

  @override
  ConsumerState<_GoalDepositModal> createState() => _GoalDepositModalState();
}

class _GoalDepositModalState extends ConsumerState<_GoalDepositModal> {
  final _amountController = TextEditingController();
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  double get _enteredAmount {
    return double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
        0.0;
  }

  Future<void> _handleSaveDeposit() async {
    final amount = _enteredAmount;
    if (amount <= 0) {
      setState(() => _errorMessage = 'Please enter a valid deposit amount');
      return;
    }

    // A deposit always comes from Personal spending and lands in Savings, where
    // the goal's money is kept. A split with no Personal spending leaves it in
    // Savings, so the goal only counts it.
    final allocation = ref.read(allocationProvider).valueOrNull;
    final savings = allocation?.savings;
    final spending = allocation?.spending;
    final source = spending ?? savings;
    if (source != null &&
        CurrencyFormatter.toCentavos(amount) >
            CurrencyFormatter.toCentavos(source.left)) {
      setState(
        () => _errorMessage =
            '${source.name} only has '
            '${CurrencyFormatter.format(source.left < 0 ? 0 : source.left)}.',
      );
      return;
    }
    final moveFirst = spending != null && savings != null;
    if (moveFirst && !ref.read(isOnlineProvider)) {
      setState(
        () => _errorMessage =
            'Moving from ${spending.name} into ${savings.name} needs an '
            'internet connection.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      AppHaptics.mediumImpact();
      // The server moves the money from Personal spending into Savings and
      // counts it toward the goal in one step.
      await ref
          .read(budgetRepositoryProvider)
          .addGoalContribution(
            goalId: widget.goal.id,
            amount: amount,
            fromKey: moveFirst ? spending.key : null,
          );
      ref.invalidate(allocationProvider);
      if (mounted) {
        // Toast first: this sheet's context unmounts right after the pop.
        final queued = !ref.read(isOnlineProvider);
        KasyabaToast.showSuccess(
          context,
          queued
              ? 'Deposit saved offline'
              : 'Deposited ${CurrencyFormatter.format(amount)}',
          subtitle: queued
              ? "Will sync when you're online."
              : 'Added to ${widget.goal.name}',
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = friendlyErrorMessage(
            e,
            fallback: 'Could not save your deposit. Please try again.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final allocation = ref.watch(allocationProvider).valueOrNull;
    final savings = allocation?.savings;
    final spending = allocation?.spending;
    final source = spending ?? savings;
    final isOnline = ref.watch(isOnlineProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    // Calibrated clearance so CTA button sits cleanly above the floating dock
    final effectiveBottomPadding = bottomInset > 0
        ? (bottomInset + 20.0)
        : DashboardTokens.dockClearance;

    final canSubmit = !_isSubmitting;

    final depositAmt = _enteredAmount;
    final projectedCurrent = widget.goal.currentAmount + depositAmt;
    final projectedPercent = widget.goal.targetAmount > 0
        ? percentDone(projectedCurrent, widget.goal.targetAmount)
        : 0;

    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          filled: false,
          fillColor: Colors.transparent,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      child: AppSheet(
        color: context.kColors.card,
        padding: EdgeInsets.fromLTRB(20, 8, 20, effectiveBottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title
            Text(
              'Deposit to ${widget.goal.name}',
              style: GoogleFonts.bricolageGrotesque(
                color: context.kColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),

            // ── Amount, the same card the other add forms use ────
            PopupAmountCard(
              fieldKey: const ValueKey('deposit-amount'),
              controller: _amountController,
              inputFormatters: [currencyAmountInputFormatter],
              onChanged: (_) => setState(() {}),
              below: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: RichText(
                      textAlign: TextAlign.center,
                      text: TextSpan(
                        style: GoogleFonts.dmSans(
                          color: context.kColors.textSecondary,
                          fontSize: 13,
                        ),
                        children: [
                          TextSpan(
                            text:
                                '${widget.goal.name}: ${CurrencyFormatter.format(widget.goal.currentAmount)} → ',
                          ),
                          TextSpan(
                            text:
                                '${CurrencyFormatter.format(projectedCurrent)} ($projectedPercent%)',
                            style: GoogleFonts.dmSans(
                              color: context.kColors.success,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  FormulaExamples.goalProgress(
                    projectedCurrent,
                    widget.goal.targetAmount,
                    projectedPercent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── From: Personal spending, moved into Savings ──────
            PopupRowCard(
              key: const ValueKey('deposit-from'),
              label: 'From',
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      source?.name ?? 'Savings',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        color: context.kColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (source != null)
                    Text(
                      CurrencyFormatter.format(source.left),
                      style: GoogleFonts.dmSans(
                        color: context.kColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // ── To: Savings, where the money stays for the goal ──
            PopupRowCard(
              key: const ValueKey('deposit-to'),
              label: 'To',
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      savings?.name ?? 'Savings',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        color: context.kColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    'for ${widget.goal.name}',
                    style: GoogleFonts.dmSans(
                      color: context.kColors.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ── Explanatory Note ─────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                spending != null && savings != null
                    ? 'This money moves from ${spending.name} into ${savings.name}. It stays in ${savings.name} until you tap Goal achieved.'
                    : 'This money stays in your Savings. It counts toward the goal until you tap Goal achieved.',
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  color: context.kColors.textSecondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  color: context.kColors.danger,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 20),

            if (!isOnline) ...[
              const OfflineQueuedNote(),
              const SizedBox(height: 12),
            ],

            // ── CTA Button ───────────────────────────────────────
            PillButton(
              label: 'Save deposit',
              onPressed: canSubmit ? _handleSaveDeposit : null,
              isLoading: _isSubmitting,
            ),
          ],
        ),
      ),
    );
  }
}
