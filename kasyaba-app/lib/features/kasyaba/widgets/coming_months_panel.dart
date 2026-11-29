import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../planning/widgets/projection_widgets.dart';

/// What a purchase does to the next 12 months. For installments, every payment
/// is listed with the payday that comes before it and the money left that day.
class ComingMonthsPanel extends ConsumerStatefulWidget {
  final ProjectionQuery query;

  /// The number of installments, or null when paying in full.
  final int? installments;

  const ComingMonthsPanel({super.key, required this.query, this.installments});

  @override
  ConsumerState<ComingMonthsPanel> createState() => _ComingMonthsPanelState();
}

class _ComingMonthsPanelState extends ConsumerState<ComingMonthsPanel> {
  static const int _shortList = 4;

  bool _showAll = false;

  String _day(DateTime? date) =>
      date == null ? '' : DateFormat('MMM d, yyyy').format(date);

  @override
  Widget build(BuildContext context) {
    final projection = ref.watch(projectionProvider(widget.query));

    return ProjectionPanel(
      children: [
        Text('OVER THE NEXT 12 MONTHS', style: projectionLabel(context)),
        const SizedBox(height: 8),
        ...projection.when(
          loading: () => [const Text('Working out the coming months…')],
          error: (error, _) => [
            Text(
              error is ProjectionUnavailable
                  ? 'The 12-month outlook is not available yet.'
                  : 'The 12-month outlook needs a connection.',
            ),
          ],
          data: _content,
        ),
      ],
    );
  }

  List<Widget> _content(Projection data) {
    final colors = context.kColors;
    final count = widget.installments;
    final payments = data.installmentPayments;
    final uncovered = payments.where((p) => !p.isCovered).firstOrNull;
    final isShort = data.firstShortfallOn != null;
    final end = data.months.isEmpty ? null : data.months.last;
    final shown = _showAll ? payments : payments.take(_shortList).toList();

    final String verdict;
    if (uncovered != null) {
      verdict =
          'Payment ${uncovered.number} on ${_day(uncovered.date)} is not covered: you would be ${CurrencyFormatter.format(-uncovered.balanceAfter)} short, even counting your paydays.';
    } else if (isShort) {
      verdict =
          'Money may run short on ${_day(data.firstShortfallOn)}, by up to ${CurrencyFormatter.format(-data.lowestBalance)}.';
    } else {
      verdict =
          '${count == null ? 'You' : 'Every payment fits, and you'} stay above ₱0. The lowest point is ${CurrencyFormatter.format(data.lowestBalance)} on ${_day(data.lowestOn)}.';
    }

    return [
      Text(
        verdict,
        style: projectionStrong(
          context,
          13.5,
          uncovered != null || isShort ? colors.danger : colors.success,
        ),
      ),
      if (end != null)
        ProjectionLine(
          label:
              'Balance by the end of ${DateFormat('MMM yyyy').format(end.month)}',
          amount: end.closingBalance,
        ),
      if (count != null) ...[
        for (final payment in shown)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Payment ${payment.number} of $count · ${DateFormat('MMM d, yyyy').format(payment.date)}',
                        style: projectionStrong(context, 13),
                      ),
                      Text(
                        payment.paydayBefore == null
                            ? 'Due before your next pay arrives'
                            : 'After your ${DateFormat('MMM d').format(payment.paydayBefore!)} pay',
                        style: projectionMuted(context).copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  payment.isCovered
                      ? '${CurrencyFormatter.format(payment.balanceAfter)} left'
                      : '${CurrencyFormatter.format(-payment.balanceAfter)} short',
                  style: projectionStrong(
                    context,
                    13,
                    payment.isCovered ? null : colors.danger,
                  ),
                ),
              ],
            ),
          ),
        if (payments.length > _shortList)
          TextButton(
            onPressed: () => setState(() => _showAll = !_showAll),
            child: Text(
              _showAll
                  ? 'Show fewer payments'
                  : 'Show all ${payments.length} payments',
              style: projectionStrong(context, 14),
            ),
          ),
        if (payments.length < count)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'The other ${count - payments.length} payments fall after this 12-month view.',
              style: projectionMuted(context).copyWith(fontSize: 12),
            ),
          ),
      ],
      const SizedBox(height: 10),
      Text(
        estimateNote(data),
        style: projectionMuted(context).copyWith(fontSize: 12),
      ),
    ];
  }
}
