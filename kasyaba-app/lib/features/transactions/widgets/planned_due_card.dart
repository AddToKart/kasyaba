import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';

/// "Did this happen?" for planned entries whose date has arrived. They stay
/// out of the balance until the user confirms them, because expected income
/// or spending may not have happened.
class PlannedDueCard extends ConsumerStatefulWidget {
  /// Space added below the card when it is visible.
  final double bottomSpacing;

  const PlannedDueCard({super.key, this.bottomSpacing = 14});

  @override
  ConsumerState<PlannedDueCard> createState() => _PlannedDueCardState();
}

class _PlannedDueCardState extends ConsumerState<PlannedDueCard> {
  static const int _shown = 3;
  final Set<String> _busy = {};

  Future<void> _run(
    TransactionEntry entry,
    Future<void> Function() action,
    String done,
  ) async {
    if (!ref.read(isOnlineProvider)) {
      KasyabaToast.showInfo(context, 'This needs an internet connection.');
      return;
    }
    setState(() => _busy.add(entry.id));
    try {
      await action();
      if (mounted) KasyabaToast.showSuccess(context, done);
    } catch (e) {
      if (mounted) {
        KasyabaToast.showError(
          context,
          friendlyErrorMessage(e, fallback: 'Could not update this entry.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(entry.id));
    }
  }

  Future<void> _move(TransactionEntry entry) async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final date = await showDatePicker(
      context: context,
      helpText: 'When do you expect it now?',
      initialDate: tomorrow,
      firstDate: tomorrow,
      lastDate: DateTime(now.year + 2, 12, 31),
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (date == null || !mounted) return;
    await _run(
      entry,
      () => ref.read(transactionMutatorProvider).reschedulePlanned(entry, date),
      'Moved to ${DateFormat('MMM d').format(date)}',
    );
  }

  Future<void> _remove(TransactionEntry entry) async {
    final confirmed = await showKasyabaConfirmDialog(
      context,
      title: 'Remove this planned entry?',
      message:
          '"${entry.displayTitle}" will be deleted. Your balance is unchanged.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    await _run(
      entry,
      () => ref.read(transactionMutatorProvider).deleteTransaction(entry),
      'Planned entry removed',
    );
  }

  @override
  Widget build(BuildContext context) {
    final due =
        (ref.watch(plannedTransactionsProvider).valueOrNull ??
                const <TransactionEntry>[])
            .where((entry) => entry.isAwaitingConfirmation)
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    if (due.isEmpty) return const SizedBox.shrink();

    final colors = context.kColors;
    final muted = GoogleFonts.dmSans(
      fontSize: 12.5,
      height: 1.4,
      color: colors.textSecondary,
    );
    TextStyle strong(double size) => GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomSpacing),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.warning),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Did this happen?', style: strong(16)),
            const SizedBox(height: 2),
            Text(
              'Planned entries change your balance only after you confirm them.',
              style: muted,
            ),
            for (final entry in due.take(_shown)) ...[
              Divider(height: 18, color: colors.divider),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(entry.displayTitle, style: strong(14.5)),
                        Text(
                          'Planned for ${DateFormat('MMM d').format(entry.date)}',
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.withSign(
                      entry.isTransfer ? '' : (entry.isExpense ? '−' : '+'),
                      entry.amount,
                    ),
                    style: strong(14.5),
                  ),
                ],
              ),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: _busy.contains(entry.id)
                        ? null
                        : () => _run(
                            entry,
                            () => ref
                                .read(transactionMutatorProvider)
                                .confirmPlanned(entry),
                            'Added to your balance',
                          ),
                    child: Text('Yes, it happened', style: strong(13)),
                  ),
                  TextButton(
                    onPressed: _busy.contains(entry.id)
                        ? null
                        : () => _move(entry),
                    child: Text('Not yet', style: strong(13)),
                  ),
                  TextButton(
                    onPressed: _busy.contains(entry.id)
                        ? null
                        : () => _remove(entry),
                    child: Text(
                      'Remove',
                      style: strong(13).copyWith(color: colors.danger),
                    ),
                  ),
                ],
              ),
            ],
            if (due.length > _shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${due.length - _shown} more after these.',
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
